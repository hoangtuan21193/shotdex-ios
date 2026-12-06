import ImageIO
import SwiftUI

/// Selection ⋯ → Upload to Server (FS-15.02). One sheet, four states:
/// prepare, uploading, a conflict inside uploading, and the result with the
/// offer to delete. Tier A — it is a form and a report, not a canvas.
struct ServerUploadSheet: View {
    @Environment(\.theme) private var theme
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ServerUploadModel
    @State private var isAddingServer = false
    /// Upload after the free week (FS-27 §3.2): a sheet opened in the week
    /// and still open after it asks again at Upload, like the Mac.
    @State private var unlockRequest: UnlockRequest?
    @State private var isConfirmingCancel = false
    @State private var isConfirmingDelete = false
    /// Server sources the deletable photos stay in (FS-19.03 §8).
    @State private var keepingSources: [String] = []
    /// The folder picker, pushed over the prepare step (FS-15.02 §2a).
    @State private var folderPath: [FolderPickerRoute] = []
    /// ⋯ → Add Connection…: the sheet opens on the form.
    private let startsAddingConnection: Bool

    init(model: ServerUploadModel, startsAddingConnection: Bool = false) {
        _model = State(initialValue: model)
        self.startsAddingConnection = startsAddingConnection
    }

    var body: some View {
        NavigationStack(path: $folderPath) {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(for: FolderPickerRoute.self) { route in
                    ServerBrowserScreen(model: route.model) { chosen in
                        model.folder = chosen
                        folderPath = []
                    }
                }
        }
        .interactiveDismissDisabled(model.stage == .uploading)
        .unlockSheet(item: $unlockRequest)
        .task {
            await model.load()
            if model.servers.isEmpty || startsAddingConnection { isAddingServer = true }
        }
        .formSheet(isPresented: $isAddingServer) {
            FileServerFormScreen(draft: FileServerDraft()) { saved in
                model.reloadServers(select: saved.id)
            }
        }
        // Leaving the app stops the batch the way Cancel does: iOS gives a
        // background app seconds, and a half-sent RAW is worth nothing.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, model.stage == .uploading { model.cancel() }
        }
        .onDisappear { model.tearDown() }
        .alert("Stop Uploading?", isPresented: $isConfirmingCancel) {
            Button("Stop", role: .destructive) { model.cancel() }
            Button("Keep Uploading", role: .cancel) {}
        } message: {
            Text("Files already uploaded stay on the server.")
        }
        .alert(
            deleteTitle,
            isPresented: $isConfirmingDelete
        ) {
            Button("Delete", role: .destructive) {
                Task { await model.deleteUploaded() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(FreeUpSpaceNote.message(
                String(localized: "They move to Recently Deleted and free up space after 30 days, or when you empty it in Photos. If iCloud Photos is on, they are also deleted from iCloud and your other devices."),
                keepingSources: keepingSources
            ))
        }
        .alert(
            "Couldn't Delete Photos",
            isPresented: Binding(get: { model.deleteError != nil }, set: { if !$0 { model.deleteError = nil } }),
            presenting: model.deleteError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private var title: String {
        switch model.stage {
        case .preparing: String(localized: "Upload to Server")
        case .uploading: model.pendingConflict == nil ? String(localized: "Uploading") : String(localized: "File Already Exists")
        case .finished: String(localized: "Upload Finished")
        }
    }

    private var deleteTitle: String {
        String(localized: "Delete \(model.summary.deletableAssetIds.count) Photos from This Device?", comment: "Upload to Server: confirm deleting the uploaded photos")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        switch model.stage {
        case .preparing:
            ToolbarItem(placement: .cancellationAction) {
                ToolbarCancelButton("Cancel") { dismiss() }
            }
            .prefersVerticalBar()
            ToolbarItem(placement: .confirmationAction) {
                ToolbarConfirmButton("Upload") {
                    let model = model
                    Task {
                        await dependencies.access.runPaid(.uploadToServer, present: { unlockRequest = $0 }) { model.start() }
                    }
                }
                    .disabled(!model.canStart)
            }
            .prefersVerticalBar()
        case .uploading:
            ToolbarItem(placement: .cancellationAction) {
                ToolbarCancelButton("Cancel") { isConfirmingCancel = true }
            }
            .prefersVerticalBar()
        case .finished:
            ToolbarItem(placement: .confirmationAction) {
                ToolbarConfirmButton("Done") { dismiss() }
            }
            .prefersVerticalBar()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .preparing: prepareForm
        case .uploading:
            if let conflict = model.pendingConflict {
                ServerUploadConflictView(conflict: conflict, model: model)
            } else {
                progressView
            }
        case .finished: resultForm
        }
    }

    // MARK: Prepare

    /// Where the files go on the leading side, which files on the trailing
    /// one once the sheet is wide enough (board `DI_ServerUpload`).
    private var prepareForm: some View {
        AdaptiveFormColumns {
            Section {
                if model.servers.isEmpty {
                    Button("Add Connection…") { isAddingServer = true }
                        .foregroundStyle(theme.textPrimary)
                } else {
                    if model.servers.count > 1 {
                        Picker("Connection", selection: Binding(get: { model.selectedServerId }, set: { model.select($0) })) {
                            ForEach(model.servers) { server in
                                Text(server.name).tag(Optional(server.id))
                            }
                        }
                    } else if let server = model.selectedServer {
                        LabeledContent("Connection", value: server.name)
                    }
                    if let server = model.selectedServer {
                        folderRow(server)
                        Toggle("Date Folders", isOn: $model.usesDateFolders)
                    }
                    Button("Add Connection…") { isAddingServer = true }
                        .foregroundStyle(theme.textPrimary)
                }
            } footer: {
                if model.selectedServer != nil {
                    Text(model.usesDateFolders
                         ? String(localized: "Photos go into year and day folders inside this folder, by the date they were taken — such as \(Self.dateFolderExample).", comment: "Upload to Server: Date Folders on")
                         : String(localized: "Photos go straight into this folder.", comment: "Upload to Server: Date Folders off"))
                }
            }
        } trailing: {
            Section {
                Picker("Files", selection: $model.fileKind) {
                    ForEach(ServerUploadFileKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                ListSectionHeader(Text("Files"))
            } footer: {
                summaryFooter
            }
            Section {
                Label("Keep ShotDex open until the upload finishes. The screen stays on.", systemImage: "iphone")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    /// Today's year and day folders, as the footer's example.
    private static var dateFolderExample: String {
        ServerUploadPath.dayFolder(folder: "", captureDate: Date())
    }

    /// Folder, with where it is on the server; opens the browser at it.
    private func folderRow(_ server: FileServer) -> some View {
        Button {
            guard let session = model.openBrowseSession() else { return }
            let dependencies = dependencies
            let picker = ServerBrowserModel(session: session, start: model.folder, mode: .chooseFolder) { path in
                ServerFolderModel(
                    session: session,
                    folder: path,
                    cache: dependencies.serverThumbnails,
                    downloads: dependencies.serverDownloads,
                    existingAssetIds: { PhotoKitAssetCreator.existingAssetIds($0) }
                )
            }
            folderPath = [FolderPickerRoute(model: picker)]
        } label: {
            HStack {
                Text("Folder")
                    .foregroundStyle(.primary)
                Spacer()
                Text(Self.displayPath(model.folder, on: server))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                DisclosureChevron()
            }
            .contentShape(Rectangle())
        }
        // A row that opens a screen, like a navigation link — not the
        // form's blue action text.
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Choose or create a folder on the server")
    }

    /// The path from the machine's root for SMB (the share first) and
    /// WebDAV; `Home/folder` for SFTP, whose paths start at the login's home.
    private static func displayPath(_ folder: String, on server: FileServer) -> String {
        if server.transferProtocol == .files {
            var at = server
            at.folder = folder
            return at.folderDescription
        }
        guard server.transferProtocol == .sftp else { return folder.isEmpty ? "/" : folder }
        let home = String(localized: "Home", comment: "Upload to Server: the SFTP login's home folder, the top of the folder browser")
        return folder.isEmpty ? home : "\(home)/\(folder)"
    }

    @ViewBuilder
    private var summaryFooter: some View {
        if let summary = model.planSummary {
            VStack(alignment: .leading, spacing: 4) {
                Text("^[\(summary.photoCount) photo](inflect: true) · ^[\(summary.fileCount) file](inflect: true) · ~\(ByteCountFormatter.string(fromByteCount: summary.estimatedBytes, countStyle: .file))",
                     comment: "Upload to Server prepare summary: photos, files and estimated size")
                if summary.skippedPhotoCount > 0 {
                    Text("\(summary.skippedPhotoCount) have no RAW and will be skipped.",
                         comment: "Upload to Server, Only RAW: photos without a RAW file")
                }
            }
        } else {
            HStack(spacing: 6) {
                ProgressView().progressTint().controlSize(.small)
                Text("Reading files…")
            }
        }
    }

    // MARK: Progress

    private var progressView: some View {
        Form {
            Section {
                JobProgressBlock(
                    title: String(localized: "Uploading \(model.progress.fileIndex + 1) of \(model.progress.fileCount)",
                                  comment: "Upload to Server progress headline"),
                    fraction: model.progress.fraction,
                    detail: byteLine,
                    barLabel: Text("Upload progress")
                )
                LabeledContent(model.progress.filename, value: phaseTitle(model.progress.phase))
                    .lineLimit(1)
                    .truncationMode(.middle)
            } footer: {
                Text("Keep ShotDex open until the upload finishes. The screen stays on.")
            }
        }
        .themedList()
    }

    private var byteLine: String {
        let done = ByteCountFormatter.string(fromByteCount: model.progress.bytesDone / 2, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: model.progress.bytesTotal / 2, countStyle: .file)
        guard let seconds = model.progress.secondsLeft else {
            return String(localized: "\(done) of \(total)", comment: "Upload to Server: bytes sent of total")
        }
        return String(localized: "\(done) of \(total) · ", comment: "Upload to Server: bytes sent of total before the time left, e.g. 1.2 GB of 4 GB · About 3 min left") + TimeLeftFormat.string(seconds: seconds)
    }

    private func phaseTitle(_ phase: ServerUploadPhase) -> String {
        switch phase {
        case .preparing: String(localized: "Preparing", comment: "Upload to Server: reading the original out of Photos / iCloud")
        case .uploading: String(localized: "Uploading", comment: "Upload to Server: sending the file")
        case .verifying: String(localized: "Verifying", comment: "Upload to Server: reading the file back to check its checksum")
        }
    }

    // MARK: Result

    private var resultForm: some View {
        let summary = model.summary
        return Form {
            Section {
                if summary.uploadedPhotoCount > 0 {
                    Text("Uploaded ^[\(summary.uploadedPhotoCount) photo](inflect: true) (\(ByteCountFormatter.string(fromByteCount: summary.uploadedBytes, countStyle: .file))) to \(model.selectedServer?.name ?? "")",
                         comment: "Upload to Server result headline")
                        .font(.headline)
                } else {
                    Text("Nothing was uploaded.")
                        .font(.headline)
                }
                if let stop = summary.stopMessage {
                    Text(stop).foregroundStyle(theme.textSecondary)
                }
                if summary.skippedFileCount > 0 {
                    Text("^[\(summary.skippedFileCount) file](inflect: true) skipped because they were already on the server.",
                         comment: "Upload to Server result: files the user chose to skip")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            if !summary.deletableAssetIds.isEmpty {
                Section {
                    Button(role: .destructive) {
                        keepingSources = (try? dependencies.serverUploads.keepingSources(assetIds: summary.deletableAssetIds)) ?? []
                        isConfirmingDelete = true
                    } label: {
                        HStack {
                            Label("Delete \(summary.deletableAssetIds.count) from This Device", systemImage: "trash")
                                // The glyph otherwise keeps the list's blue
                                // beside the red text.
                                .foregroundStyle(theme.danger)
                            if model.isDeleting { Spacer(); ProgressView().progressTint() }
                        }
                    }
                    .disabled(model.isDeleting)
                } footer: {
                    Text("Only photos whose every original file is verified on a server are included.")
                }
            }
            if !summary.partiallyUploaded.isEmpty {
                Section {
                    ForEach(summary.partiallyUploaded.sorted(by: { $0.key < $1.key }), id: \.key) { _, missing in
                        Text("Kept on this device — \(missing.joined(separator: ", ")) not on a server",
                             comment: "Upload to Server result: a photo that cannot be deleted yet, and which of its files are missing")
                            .font(.footnote)
                    }
                } header: {
                    ListSectionHeader(Text("Not Offered for Deletion"))
                }
            }
            if !summary.failures.isEmpty || summary.notAttemptedCount > 0 {
                Section {
                    ForEach(summary.failures) { failure in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(failure.filename)
                            Text(failure.reason)
                                .font(.footnote)
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    if summary.notAttemptedCount > 0 {
                        Text("^[\(summary.notAttemptedCount) file](inflect: true) not uploaded yet.", comment: "Upload to Server result: files the stopped batch never reached")
                            .foregroundStyle(theme.textSecondary)
                    }
                    if model.hasRemaining {
                        Button(summary.uploadedPhotoCount == 0 ? "Try Again" : "Upload Remaining") {
                            model.uploadRemaining()
                        }
                    }
                } header: {
                    ListSectionHeader(Text("Not Uploaded"))
                }
            }
        }
        .themedList()
    }
}

/// Same name on the server (FS-15.02 §5): the two files side by side, and
/// the three answers.
private struct ServerUploadConflictView: View {
    @Environment(\.theme) private var theme
    let conflict: ServerUploadConflict
    let model: ServerUploadModel
    @State private var appliesToRemaining = false
    @State private var localImage: CGImage?
    @State private var remoteImage: CGImage?
    @State private var isLoadingRemote = true

    var body: some View {
        Form {
            Section {
                Text("\(conflict.item.file.filename) is already in this folder on the server, with different contents.",
                     comment: "Upload to Server conflict explanation")
                HStack(alignment: .top, spacing: 12) {
                    side(title: String(localized: "On This Device"), image: localImage, isLoading: false, bytes: conflict.localBytes)
                    side(title: String(localized: "On Server"), image: remoteImage, isLoading: isLoadingRemote, bytes: conflict.remoteBytes)
                }
                .padding(.vertical, 4)
            }
            Section {
                // Red: it overwrites the file already on the server.
                Button("Replace", role: .destructive) { answer(.replace) }
                Button("Keep Both") { answer(.keepBoth) }
                Button("Skip") { answer(.skip) }
                Toggle("Apply to Remaining Conflicts", isOn: $appliesToRemaining)
            } footer: {
                Text("Keep Both saves the new file under the next free name, such as \(ServerUploadPath.nextFreeName(for: conflict.item.file.filename, existing: [conflict.item.file.filename])).",
                     comment: "Upload to Server conflict: how Keep Both names the new file")
            }
        }
        .themedList()
        .task(id: conflict.id) {
            localImage = Self.thumbnail(of: conflict.localURL)
            isLoadingRemote = true
            if let url = await model.downloadConflictPreview(conflict) {
                remoteImage = Self.thumbnail(of: url)
                try? FileManager.default.removeItem(at: url)
            }
            isLoadingRemote = false
        }
    }

    private func answer(_ choice: ServerUploadConflictDecision.Choice) {
        model.answerConflict(.init(choice: choice, appliesToRemaining: appliesToRemaining))
    }

    private func side(title: String, image: CGImage?, isLoading: Bool, bytes: Int64) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle.app(AppTheme.Radius.sm)
                    .fill(theme.raised)
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                } else if isLoading {
                    ProgressView().progressTint()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            Text(title).font(.subheadline.weight(.semibold))
            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// A 400px thumbnail straight from the file — ImageIO reads RAW, HEIC and
    /// JPEG alike, and never decodes the full frame.
    private static func thumbnail(of url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 400,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

extension EnvironmentValues {
    /// Selection ⋯ → Upload to Server. Set by each window's root, which owns
    /// the sheet: the ids travel up to the window they were picked in, never
    /// to a shared coordinator another window could also be presenting from.
    /// Nil outside a root (previews), and the menu row is then left out.
    @Entry var presentServerUpload: PresentServerUploadAction? = nil
}

/// The value behind `presentServerUpload`: call it with the picked ids.
///
/// A struct rather than a bare closure so SwiftUI can compare it. A root
/// hands in a fresh closure on every body pass, and a closure never compares
/// equal, so every screen reading the key re-rendered whenever the root did.
/// Each of those closures only sets that root's own `@State`, so any two do
/// the same thing — equal by definition.
struct PresentServerUploadAction: Equatable {
    let handler: ([String], ServerUploadTarget) -> Void

    func callAsFunction(_ assetIds: [String], _ target: ServerUploadTarget) { handler(assetIds, target) }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

/// The picked ids, frozen at the tap, and the menu row that was chosen.
struct ServerUploadRequest: Identifiable {
    let id = UUID()
    let assetIds: [String]
    let target: ServerUploadTarget
}

/// Builds the model from the environment the sheet is presented in.
struct ServerUploadHost: View {
    @Environment(AppDependencies.self) private var dependencies
    let request: ServerUploadRequest

    var body: some View {
        ServerUploadSheet(
            model: ServerUploadModel(assetIds: request.assetIds, initialServerId: request.target.connectionId, dependencies: dependencies),
            startsAddingConnection: request.target == .addConnection
        )
    }
}

/// The one screen the upload sheet pushes: the folder picker, which moves
/// between folders itself. The route carries the model: a destination
/// closure reading `@State` outside `body` gets a stale value (measured —
/// the picker opened blank).
struct FolderPickerRoute: Hashable {
    let model: ServerBrowserModel

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(model)) }
}
