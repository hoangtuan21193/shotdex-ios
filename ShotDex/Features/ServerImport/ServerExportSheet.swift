import ShotDexKit
import SwiftUI
import UniformTypeIdentifiers

/// Export… of an edit made on server photos (FS-17.06 §6): pick one or more
/// places, say what happens to the original, run, and see what arrived.
/// Tier A — a form and a report, like the upload sheet.
struct ServerExportSheet: View {
    @Environment(\.theme) private var theme
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State var model: ServerExportModel
    /// Everything arrived (and Share, if chosen, was dismissed).
    var onFinished: () -> Void

    @State private var isConfirmingReplace = false
    @State private var isPickingFolder = false
    @State private var folderPath: [FolderPickerRoute] = []
    /// Choose Another Folder after a refusal, rather than the first pick.
    @State private var picksAfterRefusal = false
    /// Folder in Files…: the system picker, Export…'s recents (FS-03.07b §8).
    @State private var isPickingFilesFolder = false
    /// The Watermark screen, pushed from its row (FS-05.04 §4).
    @State private var watermarkModel: WatermarkModel?
    /// Cancel mid-run asks first: a file being written can be left half-sent.
    @State private var isConfirmingStop = false
    /// When the run began, for "About N min left".
    @State private var exportStartedAt = Date()

    var body: some View {
        NavigationStack(path: $folderPath) {
            content
                .navigationTitle(String(localized: "Export", comment: "Server export sheet title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(for: FolderPickerRoute.self) { route in
                    ServerBrowserScreen(model: route.model) { chosen in
                        pick(route, chosen)
                    }
                }
                .navigationDestination(item: $watermarkModel) { model in
                    WatermarkScreen(model: model)
                }
        }
        .interactiveDismissDisabled(model.stage == .exporting)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, model.stage == .exporting { model.cancel() }
        }
        .onChange(of: model.stage) { _, stage in
            // A run that ends takes its confirmation with it.
            if stage == .exporting { exportStartedAt = Date() } else { isConfirmingStop = false }
        }
        .alert(String(localized: "Stop Exporting?", comment: "Server export: confirm stopping a running export"), isPresented: $isConfirmingStop) {
            Button(String(localized: "Stop", comment: "Server export: stop the running export"), role: .destructive) { model.cancel() }
            Button(String(localized: "Keep Exporting", comment: "Server export: close the stop confirmation, the export continues"), role: .cancel) {}
        } message: {
            Text("Files already sent stay where they are. The file being sent now may be left incomplete.",
                 comment: "Server export: what stopping a running export leaves behind")
        }
        .onChange(of: model.stage) { _, stage in
            guard stage == .done else { return }
            if model.report.shareFiles.isEmpty {
                onFinished()
            } else {
                // Last, over this sheet; the run ends when it closes. The
                // renders carry the photo's metadata, so the Share
                // destination takes them through the share pipeline like any
                // other share: rewritten at the Settings level, with the
                // header and the two rows (FS-08.06 AC-22).
                let files = model.report.shareFiles
                Task { @MainActor in
                    let share = await PhotoShareSheet.gather(
                        sources: files.map { file in
                            // A video the tool made goes as it is.
                            let isMovie = UTType(filenameExtension: file.pathExtension)?.conforms(to: .movie) ?? false
                            return ShareSource(id: file.path, kind: isMovie ? .video : .photo, filename: file.lastPathComponent)
                        },
                        reader: LocalFileShareReader(files: Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0) })),
                        level: .sharingDefault(),
                        onClose: onFinished
                    )
                    PhotoShareSheet.present(share)
                }
            }
        }
        .alert(replaceTitle, isPresented: $isConfirmingReplace) {
            Button(String(localized: "Replace", comment: "Server export: confirm replacing originals"), role: .destructive) { model.export() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if model.photos.count == 1 {
                Text("The original is deleted and can't be recovered.", comment: "Server export: replace one original, confirmation")
            } else {
                Text("The originals are deleted and can't be recovered.", comment: "Server export: replace originals confirmation")
            }
        }
        .confirmationDialog(
            String(localized: "Choose a Connection", comment: "Server export: pick the connection for Other Folder"),
            isPresented: $isPickingFolder
        ) {
            if !picksAfterRefusal {
                Button(String(localized: "Folder in Files…", table: ExportCopy.table, comment: "Server export Other Folder: a folder in Files, from the system picker")) {
                    isPickingFilesFolder = true
                }
            }
            ForEach(dependencies.fileServerCatalog.servers) { server in
                Button(server.name) { openPicker(on: server) }
            }
        }
        .sheet(isPresented: $isPickingFilesFolder) {
            FolderPicker { url in
                isPickingFilesFolder = false
                if let url { model.chooseFilesFolder(url, in: ExportFolderStore()) }
            }
            .ignoresSafeArea()
        }
        .task { dependencies.fileServerCatalog.reload() }
    }

    private var replaceTitle: String {
        // Through AttributedString: a plain String keeps the ^[…](inflect:)
        // markup as text.
        String(AttributedString(localized: "Replace ^[\(model.photos.count) original](inflect: true) on \(model.originServer.name)?",
                                comment: "Server export: replace originals confirmation title").characters)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        switch model.stage {
        case .choosing:
            ToolbarItem(placement: .cancellationAction) {
                ToolbarCancelButton("Cancel") { dismiss() }
            }
            .prefersVerticalBar()
            ToolbarItem(placement: .confirmationAction) {
                ToolbarConfirmButton(String(localized: "Export", comment: "Server export: run")) {
                    if model.needsReplaceConfirmation { isConfirmingReplace = true } else { model.export() }
                }
                .disabled(!model.canExport)
            }
            .prefersVerticalBar()
        case .exporting:
            ToolbarItem(placement: .cancellationAction) {
                ToolbarCancelButton("Cancel") { isConfirmingStop = true }
            }
            .prefersVerticalBar()
        case .finishedWithFailures, .done:
            ToolbarItem(placement: .confirmationAction) {
                ToolbarConfirmButton("Done") { dismiss() }
            }
            .prefersVerticalBar()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .choosing: chooseForm
        case .exporting: progressForm
        case .finishedWithFailures, .done: resultForm
        }
    }

    // MARK: Choose

    private var chooseForm: some View {
        Form {
            if let composed = model.composed {
                nameSection(composed)
            }
            Section {
                row(.originalFolder,
                    title: String(localized: "Original Folder", comment: "Server export destination"),
                    detail: "\(model.originServer.name) · \(model.originFolder.isEmpty ? "/" : model.originFolder)")
                row(.photosLibrary,
                    title: String(localized: "Photos Library", comment: "Server export destination"),
                    detail: photosLibraryDetail)
                otherFolderRow
                row(.share,
                    title: String(localized: "Share", comment: "Server export destination"),
                    detail: String(localized: "Opens after the others finish.", comment: "Server export: Share row detail"))
            } header: {
                ListSectionHeader(Text("Save To", comment: "Server export: destinations section"))
            }

            if !model.isComposed {
                perPhotoSections
            }
        }
        .themedList()
    }

    private var photosLibraryDetail: String {
        switch model.composed?.tool {
        case nil:
            String(localized: "A new photo with the edit. The original stays on the server.", comment: "Server export: Photos Library row detail")
        case .video?:
            String(localized: "A new video. The originals stay on the server.", comment: "Server export: Photos Library row detail, a video made from server photos")
        default:
            String(localized: "A new photo. The originals stay on the server.", comment: "Server export: Photos Library row detail, one photo made from several server photos")
        }
    }

    /// The name one composed file goes out under (FS-17.06 §6b).
    private func nameSection(_ composed: ServerExportModel.ComposedSource) -> some View {
        Section {
            HStack(spacing: 4) {
                TextField(String(localized: "Name", comment: "Server export: name of the one file a tool made"), text: $model.name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                Text(verbatim: ".\(composed.fileExtension)")
                    .foregroundStyle(theme.textSecondary)
                    .accessibilityHidden(true)
            }
        } header: {
            ListSectionHeader(Text("Name", comment: "Server export: name section"))
        } footer: {
            if model.composedFilename == nil {
                Text("Enter a name to export.", comment: "Server export: the typed name leaves nothing")
            } else {
                Text(verbatim: "\(composed.tool.title) · \(composed.formatName)")
            }
        }
    }

    @ViewBuilder
    private var perPhotoSections: some View {
            Section {
                Picker(String(localized: "Size", comment: "Server export: Resize preset"), selection: Binding(
                    get: { model.sizePreset.id },
                    set: { id in
                        if let preset = model.sizePresets.first(where: { $0.id == id }) { model.chooseSize(preset) }
                    }
                )) {
                    ForEach(model.sizePresets) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
            } footer: {
                Text("The long side of each exported photo. The originals keep their size.", comment: "Server export: Resize footer")
            }

            if model.destinations.contains(.originalFolder) {
                Section {
                    if model.keepsOriginals {
                        Text("Save as New File", comment: "Server export: keep the original, write _edited")
                    } else {
                        Picker(String(localized: "Original", comment: "Server export: what happens to the original"), selection: $model.placement) {
                            Text("Save as New File", comment: "Server export: keep the original, write _edited").tag(ServerEditPlacement.newFile)
                            Text("Replace Original", comment: "Server export: overwrite the original").tag(ServerEditPlacement.replaceOriginal)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        .disabled(!model.canReplaceOriginals)
                    }
                } header: {
                    ListSectionHeader(Text("In the Original Folder", comment: "Server export: placement section"))
                } footer: {
                    if model.watermarkTemplate != nil {
                        Text(WatermarkCopy.watermarkedCopiesAreNew())
                    } else if model.hasRAWOriginal, !model.keepsOriginals {
                        Text("Originals in RAW stay — edits are saved as JPEG or HEIC.", comment: "Server export: why Replace Original is off")
                    } else if model.placement == .newFile {
                        Text("Saved next to the original with “_edited” added to the name.", comment: "Server export: new file naming")
                    }
                }
            }

            Section {
                Picker(String(localized: "Format", comment: "Server export: output format"), selection: $model.format) {
                    Text("JPEG").tag(ServerExportFormat.jpeg)
                    Text("HEIC").tag(ServerExportFormat.heic)
                }
                .pickerStyle(.segmented)
                .disabled(model.placement == .replaceOriginal && model.destinations.contains(.originalFolder))
            } footer: {
                Text("^[\(model.photos.count) photo](inflect: true) · \(model.format == .jpeg ? "JPEG" : "HEIC")",
                     comment: "Server export summary: photos and format")
            }

            if model.offersWatermark {
                // FS-05.04 §4: a section of its own right under Format.
                Section {
                    Button {
                        watermarkModel = model.makeWatermarkModel()
                    } label: {
                        LabeledContent(WatermarkCopy.watermark()) {
                            HStack(spacing: 6) {
                                Text(model.watermarkRowValue)
                                DisclosureChevron()
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                }
                .onChange(of: model.watermarkTemplate != nil) { _, stamps in
                    // A stamped copy never replaces the original.
                    if stamps { model.placement = .newFile }
                }
            }
    }

    private func row(_ choice: ServerExportModel.Choice, title: String, detail: String) -> some View {
        Button {
            model.toggle(choice)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail).font(.footnote).foregroundStyle(theme.textSecondary)
                }
                Spacer()
                if model.destinations.contains(choice) {
                    Image(systemName: "checkmark").foregroundStyle(theme.accent).fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.destinations.contains(choice) ? .isSelected : [])
    }

    private var otherFolderRow: some View {
        Button {
            picksAfterRefusal = false
            if (model.otherFolder == nil && model.filesFolder == nil) || !model.destinations.contains(.otherFolder) {
                isPickingFolder = true
            } else {
                model.toggle(.otherFolder)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Other Folder…", comment: "Server export destination").foregroundStyle(.primary)
                    Text(model.filesFolder?.title
                         ?? model.otherFolder.map { "\($0.server.name) · \($0.path.isEmpty ? "/" : $0.path)" }
                         ?? String(localized: "A folder on any saved connection.", comment: "Server export: Other Folder row detail"))
                        .font(.footnote).foregroundStyle(theme.textSecondary)
                }
                Spacer()
                if model.destinations.contains(.otherFolder) {
                    Image(systemName: "checkmark").foregroundStyle(theme.accent).fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.destinations.contains(.otherFolder) ? .isSelected : [])
    }

    private func openPicker(on server: FileServer) {
        let session = ServerBrowseSession(server: server, client: RemoteFileClientFactory.make(
            for: server, password: dependencies.fileServers.password(for: server.id) ?? ""
        ))
        let dependencies = dependencies
        let picker = ServerBrowserModel(session: session, start: server.folder, mode: .chooseFolder) { path in
            ServerFolderModel(
                session: session,
                folder: path,
                cache: dependencies.serverThumbnails,
                downloads: dependencies.serverDownloads,
                existingAssetIds: { PhotoKitAssetCreator.existingAssetIds($0) }
            )
        }
        folderPath = [FolderPickerRoute(model: picker)]
    }

    private func pick(_ route: FolderPickerRoute, _ path: String) {
        folderPath = []
        let chosen = ServerExportModel.OtherFolder(server: route.model.server, path: path)
        if picksAfterRefusal {
            model.chooseAnotherFolder(chosen)
        } else {
            model.otherFolder = chosen
            model.filesFolder = nil
            model.destinations.insert(.otherFolder)
        }
        Task { await route.model.session.close() }
    }

    // MARK: Progress

    /// The running export as the sheet's one subject (`ServerUploadSheet`'s
    /// pattern): a `.title3` headline, a bar the section's full width and
    /// one footnote line — where the photo is going, then the time left
    /// once the bar has moved enough to tell.
    private var progressForm: some View {
        Form {
            Section {
                JobProgressBlock(
                    title: model.progressHeadline.isEmpty
                        ? String(localized: "Preparing…", comment: "Server export: before the first render")
                        : model.progressHeadline,
                    fraction: model.progressFraction,
                    detail: progressDetailLine,
                    barLabel: Text("Export progress", comment: "Server export: VoiceOver name of the progress bar")
                )
            } footer: {
                Text("Keep ShotDex open until the export finishes.", comment: "Server export: progress footer")
            }
        }
        .themedList()
    }

    private var progressDetailLine: String? {
        let parts = [
            model.progressDetail.isEmpty ? nil : model.progressDetail,
            JobProgressCard<EmptyView>.timeLeft(fraction: model.progressFraction, since: exportStartedAt),
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Result

    private var resultForm: some View {
        Form {
            Section {
                ForEach(Array(model.report.outcomes.keys).sorted { $0.order < $1.order }) { destination in
                    resultRow(destination)
                }
            } footer: {
                if model.stage == .finishedWithFailures {
                    Text("Your edits are still here. Try again, or choose another place.", comment: "Server export: some destinations failed")
                }
            }
            if model.stage == .finishedWithFailures {
                Section {
                    Button(String(localized: "Retry Failed", comment: "Server export: run the failed destinations again")) {
                        model.retryFailed()
                    }
                    if model.hasPermissionDenied {
                        Button(String(localized: "Choose Another Folder", comment: "Server export: the server refused the write")) {
                            picksAfterRefusal = true
                            isPickingFolder = true
                        }
                    }
                }
            }
        }
        .themedList()
    }

    private func resultRow(_ destination: ServerExportDestination) -> some View {
        let failure = model.failure(at: destination)
        return HStack(alignment: .firstTextBaseline) {
            Image(systemName: failure == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(failure == nil ? theme.success : theme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title(of: destination))
                switch failure {
                case .permissionDenied?:
                    Text("You can't write to this folder.", comment: "Server export: the server refused the write")
                        .font(.footnote).foregroundStyle(theme.textSecondary)
                case .failed(let reason)?:
                    Text(reason).font(.footnote).foregroundStyle(theme.textSecondary)
                default:
                    EmptyView()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The progress section every server sheet shows while it runs — export,
/// upload, download to Photos and the photo-command fetch: a `.title3`
/// semibold headline, a bar the section's full width and one `.footnote`
/// detail line. The Form-sheet sibling of `JobProgressCard`; the sheet keeps
/// its own Cancel in the toolbar.
struct JobProgressBlock: View {
    @Environment(\.theme) private var theme
    let title: String
    let fraction: Double
    var detail: String?
    let barLabel: Text

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            Text(verbatim: title)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            ProgressView(value: min(1, max(0, fraction))).progressTint()
                .accessibilityLabel(barLabel)
                .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
            if let detail {
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, AppTheme.Spacing.sm)
        .accessibilityElement(children: .combine)
    }
}
