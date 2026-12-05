import SwiftUI

/// New Backup / Edit (FS-22.01 §2, board `PH_BackupNew` 2/5).
struct BackupFormSheet: View {
    @State var model: BackupFormModel
    /// Called with the saved job; the list starts it.
    var onSaved: (BackupJob) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.appAccent) private var accent
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var path: [Route] = []

    /// The iPad form sheet (board `IP_BackupNew`): one labelled column like
    /// the Mac's, Cancel and Start at the foot. The Duo's inner display and
    /// accessibility text sizes keep the grouped form.
    private var usesLabelledLayout: Bool {
        sizeClass == .regular && !isDuoInner && !dynamicTypeSize.isAccessibilitySize
            && UIDevice.current.userInterfaceIdiom == .pad
    }

    enum Route: Hashable {
        case organize
        case customMonth
        case customDay
        case serverFolder(FolderPickerRoute)
        case sourceFolder(String)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if usesLabelledLayout {
                    labelledForm
                        .toolbar(.hidden, for: .navigationBar)
                } else {
                    groupedForm
                }
            }
            .navigationTitle(model.isEditing
                ? String(localized: "Edit Backup", comment: "Backup form title when editing")
                : String(localized: "New Backup", comment: "Backup form title"))
            .navigationBarTitleDisplayMode(.inline)
            .alert(String(localized: "This backup already exists.", comment: "Backup form: same source, connection and folder"), isPresented: $model.duplicateError) {
                Button(String(localized: "OK", comment: "Dismiss alert"), role: .cancel) {}
            }
            .navigationDestination(for: Route.self) { route in
                destination(route)
            }
        }
    }

    private var groupedForm: some View {
            // Two columns where there is room — the Duo's inner display, where
            // this covers the screen (`formSheet`): where from and where to on
            // the left, what and when on the right (board `DI_BackupNew`).
            AdaptiveFormColumns {
                sourceSection
                destinationSection
                organizeSection
            } trailing: {
                contentSection
                whenSection
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton(String(localized: "Cancel", comment: "Backup form: close without saving")) { dismiss() }
                }
                .prefersVerticalBar()
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarConfirmButton(model.isEditing
                        ? String(localized: "Save", comment: "Backup form: save changes")
                        : String(localized: "Start", comment: "Backup form: create the job and start it")) {
                        save()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
                    .accessibilityLabel(model.isEditing
                        ? String(localized: "Save Backup", comment: "VoiceOver: save the backup form")
                        : String(localized: "Start Backup", comment: "VoiceOver: start the backup"))
                }
                .prefersVerticalBar()
            }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .organize:
            BackupOrganizeScreen(settings: $model.settings, previewRoot: previewRoot) { path.append($0 == .month ? .customMonth : .customDay) }
        case .customMonth:
            BackupCustomDateScreen(organize: $model.settings.organize, part: .month, previewRoot: previewRoot)
        case .customDay:
            BackupCustomDateScreen(organize: $model.settings.organize, part: .day, previewRoot: previewRoot)
        case .sourceFolder(let path):
            BackupSourceFolderScreen(sourceId: model.sourceId ?? "", folder: path, sourceName: model.source?.name ?? "") { chosen in
                model.sourceFolder = chosen
                self.path = []
            } open: { child in
                self.path.append(.sourceFolder(child))
            } close: {
                self.path = []
            }
        case .serverFolder(let route):
            ServerBrowserScreen(model: route.model) { chosen in
                path = []
                model.folder = chosen
                Task { await route.model.session.close() }
            }
        }
    }

    private var previewRoot: String {
        String(localized: "\(model.folder.map { $0.isEmpty ? "/" : $0 } ?? String(localized: "Backup folder", comment: "Organize preview: root when no folder is chosen yet"))  ·  on \(model.connection?.name ?? "")", comment: "Organize preview: the root line of the folder tree")
    }

    private func save() {
        if let job = model.save() {
            onSaved(job)
            dismiss()
        }
    }

    // MARK: Labelled layout (iPad)

    /// Width of the label column — "Automatic Backup" at 17pt fits.
    private static let labelWidth: CGFloat = 140
    /// Three source cards across the 500pt field column (board `IP_BackupNew`).
    private static let sourceCardWidth: CGFloat = 160

    private var labelledForm: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.lg) {
                    Text(model.isEditing
                         ? String(localized: "Edit Backup", comment: "Backup form title when editing")
                         : String(localized: "New Backup", comment: "Backup form title"))
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: AppTheme.Spacing.md, verticalSpacing: AppTheme.Spacing.md) {
                        labelledRow(String(localized: "Source", comment: "Backup form section"), alignment: .top) { sourceCards }
                        if !model.isPhotosSource, model.sourceId != nil {
                            labelledRow(String(localized: "Folder", comment: "Backup form row: which folder of the source is backed up")) {
                                chooseField(
                                    label: String(localized: "Folder", comment: "Backup form row: which folder of the source is backed up"),
                                    value: model.sourceFolder.map { $0.isEmpty ? String(localized: "Whole Source", comment: "Backup form: the entire folder or drive source") : $0 },
                                    placeholder: String(localized: "Choose a folder in \(model.source?.name ?? "")", comment: "Backup form: no source folder chosen yet; the argument names the source")
                                ) { path.append(.sourceFolder("")) }
                            }
                        }
                        if model.connections.isEmpty {
                            labelledRow(String(localized: "Connection", comment: "Backup form row: which server")) {
                                NavigationLink {
                                    FileServerFormScreen(draft: FileServerDraft()) { saved in
                                        model.reloadChoices()
                                        model.choose(connection: saved.id)
                                    }
                                } label: {
                                    Text(String(localized: "Add a Server", comment: "Backup form: no connection yet"))
                                }
                                .buttonStyle(.bordered)
                            }
                        } else {
                            labelledRow(String(localized: "Connection", comment: "Backup form row: which server")) {
                                Picker(String(localized: "Connection", comment: "Backup form row: which server"), selection: Binding(
                                    get: { model.connectionId ?? "" },
                                    set: { model.choose(connection: $0) }
                                )) {
                                    ForEach(model.connections) { server in
                                        Label(server.name, systemImage: "server.rack").tag(server.id)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .buttonStyle(.bordered)
                                .tint(.primary)
                                .disabled(model.isEditing)
                            }
                            labelledRow(String(localized: "Folder", comment: "Backup form row: folder on the server")) {
                                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                                    chooseField(
                                        label: String(localized: "Folder", comment: "Backup form row: folder on the server"),
                                        value: model.folder.map { $0.isEmpty ? "/" : $0 },
                                        placeholder: String(localized: "Choose a folder on \(model.connection?.name ?? "")", comment: "Backup form: no server folder chosen yet; the argument names the server")
                                    ) { browseFolder() }
                                    .disabled(model.connection == nil)
                                    caption(String(localized: "Photos already in this folder — from another iPhone or copied earlier — are skipped.", comment: "Backup form: footer under the destination folder"))
                                }
                            }
                        }
                        labelledRow(String(localized: "Organize", comment: "Backup form row: how folders are laid out")) {
                            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                                NavigationLink(value: Route.organize) {
                                    HStack {
                                        Text(BackupOrganizeText.summary(model.settings.organize))
                                            .foregroundStyle(.primary)
                                        Spacer(minLength: AppTheme.Spacing.sm)
                                        Image(systemName: "chevron.right")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, AppTheme.Spacing.md)
                                    .frame(minHeight: AppTheme.Size.minTouch)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle.app(AppTheme.Radius.sm))
                                }
                                .buttonStyle(.plain)
                                .hoverEffect(.highlight)
                                .accessibilityLabel(String(localized: "Organize", comment: "Backup form row: how folders are laid out"))
                                .accessibilityValue(BackupOrganizeText.summary(model.settings.organize))
                                caption(String(localized: "\(BackupOrganizeText.sampleTree(model.settings.organize)). Tap Organize to change the folders, the names and where videos and RAW files go.", comment: "Backup form footer: an example path"))
                            }
                        }
                        labelledRow(String(localized: "What to Copy", comment: "Backup form section")) {
                            VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
                                Picker(String(localized: "What to Copy", comment: "Backup form section"), selection: $model.settings.content) {
                                    ForEach(BackupSettings.Content.allCases, id: \.self) { content in
                                        Text(BackupOrganizeText.content(content)).tag(content)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                Toggle(String(localized: "Include Edited Versions", comment: "Backup form switch: also copy the edited render"), isOn: $model.settings.includesEditedVersions)
                                caption("\(model.summary). \(String(localized: "Full-size originals, RAW included; iCloud photos download first.", comment: "Backup form footer"))")
                            }
                        }
                        // A switch row has no text baseline the grid can use.
                        labelledRow(String(localized: "Automatic Backup", comment: "Backup form section: the job keeps running on its own"),
                                    alignment: .top, labelTop: AppTheme.Spacing.xs) {
                            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                                // Side by side where they fit, stacked at large text.
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: AppTheme.Spacing.xl) { automaticToggles }
                                    VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) { automaticToggles }
                                }
                                caption(String(localized: "Not a one-time copy: after the first backup, every new photo and video is copied to the server by itself. You don't need to start it again.", comment: "Backup form footer: explains continuous backup"))
                            }
                        }
                    }
                }
                .padding(AppTheme.Spacing.xl)
            }
            DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth)
            HStack(spacing: AppTheme.Spacing.md) {
                // Why Start is dim, where there is room to say it (R2).
                if let reason = startBlockedReason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button(String(localized: "Cancel", comment: "Backup form: close without saving")) { dismiss() }
                    .buttonStyle(.bordered)
                    .tint(.primary)
                    // Esc on a pushed Organize or folder page must not close
                    // the whole sheet (R2).
                    .keyboardShortcut(path.isEmpty ? .cancelAction : nil)
                Button(model.isEditing
                       ? String(localized: "Save", comment: "Backup form: save changes")
                       : String(localized: "Start", comment: "Backup form: create the job and start it")) { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
                    // Return starts only from the form itself, not from a
                    // pushed Organize or folder page.
                    .keyboardShortcut(path.isEmpty ? .defaultAction : nil)
                    .accessibilityLabel(model.isEditing
                        ? String(localized: "Save Backup", comment: "VoiceOver: save the backup form")
                        : String(localized: "Start Backup", comment: "VoiceOver: start the backup"))
                    .accessibilityHint(startBlockedReason ?? "")
            }
            .controlSize(.large)
            .padding(.horizontal, AppTheme.Spacing.xl)
            .padding(.vertical, AppTheme.Spacing.lg)
        }
        .background(DarkroomTheme.background)
    }

    /// A label right-aligned on the first line of its control; `.top` for
    /// the source cards, whose first line is an icon.
    @ViewBuilder
    private var automaticToggles: some View {
        Toggle(String(localized: "Only on Wi‑Fi", comment: "Backup form switch"), isOn: $model.settings.onlyOnWiFi)
        Toggle(String(localized: "Only While Charging", comment: "Backup form switch"), isOn: $model.settings.onlyWhileCharging)
    }

    /// What Start still needs, or nil when it can go.
    private var startBlockedReason: String? {
        guard !model.canStart else { return nil }
        if model.connection == nil {
            return String(localized: "Add a server to back up to.", comment: "Backup form footer: why Start is off — no connection")
        }
        if model.folder == nil {
            return String(localized: "Choose a folder on the server to start.", comment: "Backup form footer: why Start is off — no destination folder")
        }
        return String(localized: "Choose a folder to back up to start.", comment: "Backup form footer: why Start is off — no folder chosen in the source")
    }

    private func labelledRow<Content: View>(_ label: String, alignment: VerticalAlignment = .firstTextBaseline,
                                            labelTop: CGFloat = AppTheme.Spacing.md,
                                            @ViewBuilder content: () -> Content) -> some View {
        GridRow(alignment: alignment) {
            Text(label)
                .padding(.top, alignment == .top ? labelTop : 0)
                .frame(width: Self.labelWidth, alignment: .trailing)
                .gridColumnAlignment(.trailing)
                // Every control carries this name itself (R1 a11y): read
                // once, on the control, not as a loose line before it.
                .accessibilityHidden(true)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A folder as a field with Choose… at its end (board `IP_BackupNew`);
    /// the whole row is the one button, so the field is not a dead target.
    private func chooseField(label: String, value: String?, placeholder: String, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: AppTheme.Spacing.md) {
                Text(value ?? placeholder)
                    .foregroundStyle(value == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch, alignment: .leading)
                    .darkroomPanel()
                // Accent words on a grey fill: Start is the sheet's one accent
                // button (DESIGN.md §3.1).
                Text(String(localized: "Choose…", comment: "Backup form: nothing chosen yet"))
                    .foregroundStyle(accent)
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .frame(minHeight: AppTheme.Size.minTouch)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle.app(AppTheme.Radius.sm))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? placeholder)
    }

    /// The sources as cards in a row; the chosen one carries a check.
    private var sourceCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.sm) {
                ForEach(model.sources) { option in
                    let isChosen = model.sourceId == option.id
                    Button {
                        model.choose(source: option.id)
                    } label: {
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                            HStack {
                                Image(systemName: option.systemImage)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if isChosen {
                                    Image(systemName: "checkmark").foregroundStyle(accent)
                                }
                            }
                            .padding(.bottom, AppTheme.Spacing.xs)
                            Text(option.name)
                                .lineLimit(1)
                                .foregroundStyle(option.isOnline ? .primary : .secondary)
                            Text(option.isOnline
                                 ? option.count.formatted()
                                 : String(localized: "Offline", comment: "Backup form: a source that is not connected"))
                                // The count is a readout; "Offline" is a word.
                                .font(option.isOnline ? DarkroomTheme.label(.caption) : .caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(AppTheme.Spacing.md)
                        .frame(width: Self.sourceCardWidth, alignment: .leading)
                        .background(DarkroomTheme.panel, in: RoundedRectangle.app(AppTheme.Radius.sm))
                        .overlay {
                            RoundedRectangle.app(AppTheme.Radius.sm)
                                .strokeBorder(isChosen ? Color.primary : DarkroomTheme.hairline,
                                              lineWidth: isChosen ? 2 : DarkroomTheme.hairlineWidth)
                        }
                        .contentShape(RoundedRectangle.app(AppTheme.Radius.sm))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.lift)
                    .disabled(model.isEditing && !isChosen)
                    .accessibilityLabel(option.isOnline ? "\(option.name), \(option.count.formatted())" : "\(option.name), \(String(localized: "Offline", comment: "Backup form: a source that is not connected"))")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            // Room for the chosen card's 2pt ring.
            .padding(AppTheme.Spacing.xs)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Source", comment: "Backup form section"))
    }

    // MARK: Sections

    private var sourceSection: some View {
        DarkroomSection(String(localized: "Source", comment: "Backup form section")) {
            ForEach(model.sources) { option in
                Button {
                    model.choose(source: option.id)
                } label: {
                    HStack(spacing: AppTheme.Spacing.md) {
                        Label(option.name, systemImage: option.systemImage)
                            .foregroundStyle(option.isOnline ? .primary : .secondary)
                        Spacer()
                        Text(option.isOnline
                            ? option.count.formatted()
                            : String(localized: "Offline", comment: "Backup form: a source that is not connected"))
                            .font(option.isOnline ? DarkroomTheme.label(.subheadline) : .body)
                            .foregroundStyle(.secondary)
                        Image(systemName: "checkmark")
                            .foregroundStyle(accent)
                            .opacity(model.sourceId == option.id ? 1 : 0)
                    }
                }
                .tint(.primary)
                .disabled(model.isEditing && model.sourceId != option.id)
                .accessibilityAddTraits(model.sourceId == option.id ? .isSelected : [])
            }
            if !model.isPhotosSource, model.sourceId != nil {
                NavigationLink(value: Route.sourceFolder("")) {
                    LabeledContent(String(localized: "Folder", comment: "Backup form row: which folder of the source is backed up")) {
                        chooseValue(model.sourceFolder.map { $0.isEmpty ? String(localized: "Whole Source", comment: "Backup form: the entire folder or drive source") : $0 })
                    }
                }
            }
        }
    }

    /// The chosen value, or a tinted "Choose…" while nothing is chosen.
    @ViewBuilder
    private func chooseValue(_ value: String?) -> some View {
        if let value {
            Text(value).lineLimit(1).truncationMode(.head)
        } else {
            // The rows tint themselves .primary; the accent is set outright.
            Text(String(localized: "Choose…", comment: "Backup form: nothing chosen yet")).foregroundStyle(accent)
        }
    }

    private var destinationSection: some View {
        Section {
            if model.connections.isEmpty {
                NavigationLink {
                    FileServerFormScreen(draft: FileServerDraft()) { saved in
                        model.reloadChoices()
                        model.choose(connection: saved.id)
                    }
                } label: {
                    Text(String(localized: "Add a Server", comment: "Backup form: no connection yet"))
                }
            } else {
                Picker(String(localized: "Connection", comment: "Backup form row: which server"), selection: Binding(
                    get: { model.connectionId ?? "" },
                    set: { model.choose(connection: $0) }
                )) {
                    ForEach(model.connections) { server in
                        Text(server.name).tag(server.id)
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.isEditing)

                Button {
                    browseFolder()
                } label: {
                    LabeledContent(String(localized: "Folder", comment: "Backup form row: folder on the server")) {
                        HStack(spacing: AppTheme.Spacing.xs) {
                            chooseValue(model.folder.map { $0.isEmpty ? "/" : $0 })
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .tint(.primary)
                .disabled(model.connection == nil)
            }
        } header: {
            DarkroomListHeader(Text(String(localized: "Destination", comment: "Backup form section")))
        } footer: {
            // FS-22.05 §1: duplicates are matched across the whole folder.
            Text(String(localized: "Photos already in this folder — from another iPhone or copied earlier — are skipped.", comment: "Backup form: footer under the destination folder"))
        }
    }

    private var organizeSection: some View {
        Section {
            NavigationLink(value: Route.organize) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Organize", comment: "Backup form row: how folders are laid out"))
                    Text(BackupOrganizeText.summary(model.settings.organize))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            DarkroomListHeader(Text(String(localized: "Folders on \(model.connection?.name ?? "")", comment: "Backup form section header")))
        } footer: {
            Text(String(localized: "\(BackupOrganizeText.sampleTree(model.settings.organize)). Tap Organize to change the folders, the names and where videos and RAW files go.", comment: "Backup form footer: an example path"))
        }
    }

    private var contentSection: some View {
        Section {
            ForEach(BackupSettings.Content.allCases, id: \.self) { content in
                Button {
                    model.settings.content = content
                } label: {
                    HStack {
                        Text(BackupOrganizeText.content(content))
                        Spacer()
                        Image(systemName: "checkmark")
                            .foregroundStyle(accent)
                            .opacity(model.settings.content == content ? 1 : 0)
                    }
                }
                .tint(.primary)
                .accessibilityAddTraits(model.settings.content == content ? .isSelected : [])
            }
            Toggle(String(localized: "Include Edited Versions", comment: "Backup form switch: also copy the edited render"), isOn: $model.settings.includesEditedVersions)
        } header: {
            DarkroomListHeader(Text(String(localized: "What to Copy", comment: "Backup form section")))
        } footer: {
            Text("\(model.summary). \(String(localized: "Full-size originals, RAW included; iCloud photos download first.", comment: "Backup form footer"))")
        }
    }

    private var whenSection: some View {
        Section {
            Toggle(String(localized: "Only on Wi‑Fi", comment: "Backup form switch"), isOn: $model.settings.onlyOnWiFi)
            Toggle(String(localized: "Only While Charging", comment: "Backup form switch"), isOn: $model.settings.onlyWhileCharging)
        } header: {
            DarkroomListHeader(Text(String(localized: "Automatic Backup", comment: "Backup form section: the job keeps running on its own")))
        } footer: {
            Text(String(localized: "Not a one-time copy: after the first backup, every new photo and video is copied to the server by itself. You don't need to start it again.", comment: "Backup form footer: explains continuous backup"))
        }
    }

    private func browseFolder() {
        guard let server = model.connection else { return }
        let session = ServerBrowseSession(server: server, client: RemoteFileClientFactory.make(
            for: server, password: dependencies.fileServers.password(for: server.id) ?? ""
        ))
        let dependencies = dependencies
        let picker = ServerBrowserModel(session: session, start: model.folder ?? server.folder, mode: .chooseFolder) { folder in
            ServerFolderModel(
                session: session, folder: folder, cache: dependencies.serverThumbnails,
                downloads: dependencies.serverDownloads,
                existingAssetIds: { PhotoKitAssetCreator.existingAssetIds($0) }
            )
        }
        path.append(.serverFolder(FolderPickerRoute(model: picker)))
    }
}
