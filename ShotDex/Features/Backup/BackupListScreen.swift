import SwiftUI

/// Navigation value for the Backup screen (Collections › Utilities).
struct BackupScreenDestination: Hashable {}

/// Backup (FS-22.01 §1, board `PH_Backup` 1/5): one card per job with its
/// status line. Compact width pushes a job's detail; regular width of 1000pt
/// and more shows the selected job beside the list (`IP_Backup`); the Duo's
/// inner screen lays the cards two to a row (`DI_Backup`).
struct BackupListScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openURL) private var openURL
    @Environment(\.isInShellFrame) private var isInShellFrame

    @State private var form: BackupFormModel?
    @State private var deleting: BackupJob?
    @State private var selectedJobId: String?
    @State private var editingServer: FileServer?
    /// The Unlock sheet for a backup tapped after the free week (FS-27 §5);
    /// presented here, so it shows wherever this screen is hosted.
    @State private var unlockRequest: UnlockRequest?

    private var coordinator: BackupCoordinator { dependencies.backupCoordinator }

    /// The iPad frame (`\.isInShellFrame`): the frame drops a pushed page's
    /// centred title, so Backup titles itself on the left (board `IP_Backup`).
    private var isFrame: Bool {
        isInShellFrame
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            Group {
                if coordinator.jobs.isEmpty {
                    emptyState
                } else if sizeClass == .regular, width >= 1000 {
                    split(width: width)
                } else {
                    cards(columns: sizeClass == .regular ? 2 : 1, selectable: false)
                }
            }
        }
        // The iPad frame (board `IP_Backup`): the title on the left after
        // Back, New Backup as a worded accent button; the phone keeps its
        // centred title and `+`.
        .navigationTitle(!isFrame ? String(localized: "Backup", comment: "Backup screen title") : "")
        // Its own bar in the frame, not the Utilities page's inherited title
        // mode (row 22c5); the phone keeps the page's large title.
        .navigationBarTitleDisplayMode(isFrame ? .inline : .automatic)
        .toolbar {
            if isFrame {
                ToolbarItem(placement: .topBarLeading) {
                    ShellToolbarTitle(title: String(localized: "Backup", comment: "Backup screen title"), subtitle: frameSubtitle)
                        .padding(.horizontal, AppTheme.Spacing.sm)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if isFrame {
                    frameNewBackupButton
                } else {
                    Button {
                        openForm(editing: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(String(localized: "New Backup", comment: "Backup: add a job"))
                    .disabled(dependencies.fileServerCatalog.servers.isEmpty && coordinator.jobs.isEmpty)
                }
            }
        }
        .formSheet(item: $form) { model in
            BackupFormSheet(model: model) { job in
                coordinator.jobsChanged(start: job.id)
                selectedJobId = job.id
            }
            .modifier(BackupSheetSizing())
        }
        .formSheet(item: $editingServer) { server in
            NavigationStack { FileServerFormScreen(draft: FileServerDraft(server: server)) }
        }
        .unlockSheet(item: $unlockRequest)
        .confirmationDialog(
            String(localized: "Delete this backup?", comment: "Backup: confirm deleting a job"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { job in
            Button(String(localized: "Delete Backup", comment: "Backup: delete the job"), role: .destructive) {
                coordinator.pause(job.id)
                try? dependencies.backups.delete(id: job.id)
                coordinator.jobsChanged()
            }
        } message: { _ in
            Text(String(localized: "Files already on the server stay there.", comment: "Backup: deleting a job deletes nothing on the server"))
        }
        .navigationDestination(for: BackupJobRoute.self) { route in
            BackupRunningScreen(jobId: route.jobId)
        }
        .onAppear {
            coordinator.reload()
            coordinator.sourcesTick()
            dependencies.fileServerCatalog.reload()
        }
    }

    /// The worded accent pill of the board (`IP_Backup`). An HStack, not a
    /// Label: the iOS 26 toolbar draws a Label as its icon only (the viewer's
    /// Edit does the same).
    @ViewBuilder
    private var frameNewBackupButton: some View {
        let button = Button {
            openForm(editing: nil)
        } label: {
            HStack(spacing: AppTheme.Spacing.sm) {
                Image(systemName: "plus")
                Text(String(localized: "New Backup", comment: "Backup: add a job"))
            }
            .fontWeight(.semibold)
            .foregroundStyle(AppAccent.onFill)
        }
        .tint(AppAccent.fill)
        .disabled(dependencies.fileServerCatalog.servers.isEmpty && coordinator.jobs.isEmpty)
        .accessibilityLabel(String(localized: "New Backup", comment: "Backup: add a job"))
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    /// "4 backups · each one watches its source" under the frame title
    /// (board `IP_Backup`); nothing while there is no backup.
    private var frameSubtitle: String {
        let count = coordinator.jobs.count
        guard count > 0 else { return "" }
        return String(localized: "\(count) backups · each one watches its source",
                      comment: "Backup frame subtitle: how many jobs (plural); each keeps watching its source")
    }

    // MARK: Layouts

    private var emptyState: some View {
        ContentUnavailableView {
            Label(String(localized: "No Backups", comment: "Backup: empty state title"), systemImage: "clock.arrow.circlepath")
        } description: {
            Text(String(localized: "Back up a whole library to your NAS.", comment: "Backup: empty state line"))
        } actions: {
            if dependencies.fileServerCatalog.servers.isEmpty {
                NavigationLink {
                    FileServerFormScreen(draft: FileServerDraft()) { _ in dependencies.fileServerCatalog.reload() }
                } label: {
                    Text(String(localized: "Add a Server", comment: "Backup: no connection yet"))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button(String(localized: "New Backup", comment: "Backup: add a job")) { openForm(editing: nil) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
    }

    private func cards(columns: Int, selectable: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AppTheme.Spacing.lg, alignment: .top), count: columns),
                          alignment: .leading, spacing: AppTheme.Spacing.md) {
                    ForEach(coordinator.jobs) { job in
                        card(job, selectable: selectable)
                    }
                }
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, AppTheme.Spacing.lg)
            }
            .padding(.horizontal, AppTheme.Size.screenMargin)
            .padding(.bottom, AppTheme.Spacing.xxl * 2)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func split(width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            cards(columns: 1, selectable: true)
                .frame(width: 440 + AppTheme.Size.screenMargin * 2)
            Group {
                if let id = selectedJobId ?? coordinator.jobs.first?.id {
                    BackupRunningScreen(jobId: id, isEmbedded: true) {
                        if let job = coordinator.jobs.first(where: { $0.id == id }) { openForm(editing: job) }
                    }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
        }
    }

    @ViewBuilder
    private func card(_ job: BackupJob, selectable: Bool) -> some View {
        let content = BackupJobCard(job: job, isSelected: selectable && (selectedJobId ?? coordinator.jobs.first?.id) == job.id) { action in
            perform(action, job: job)
        }
        .contextMenu {
            Button { openForm(editing: job) } label: {
                Label(String(localized: "Edit", comment: "Backup: edit a job"), systemImage: "pencil")
            }
            Button { backUpNow(job) } label: {
                Label(String(localized: "Back Up Now", comment: "Backup: compare the source now"), systemImage: "arrow.clockwise")
            }
            Button(role: .destructive) { deleting = job } label: {
                Label(String(localized: "Delete Backup", comment: "Backup: delete the job"), systemImage: "trash")
            }
        }
        if selectable {
            Button { selectedJobId = job.id } label: { content }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: BackupJobRoute(jobId: job.id)) { content }
                .buttonStyle(.plain)
        }
    }

    /// Every layout says where Edit, Back Up Now and Delete are: the long
    /// press is their only way in, pushed on a phone or the Duo as much as
    /// selected in the iPad split.
    private var footnote: String {
        let base = String(localized: "Each backup watches its source and copies new photos and videos as they appear — full-size originals, downloaded from iCloud first when needed. Photos already in the destination folder — copied by another phone or by hand — are skipped, and a stopped backup picks up where it left off.", comment: "Backup screen footnote")
        return base + " " + String(localized: "Long-press a backup to edit, back up now or delete it.", comment: "Backup footnote: where the job actions are")
    }

    private func perform(_ action: BackupStatusText.Action, job: BackupJob) {
        switch action {
        case .pause: coordinator.pause(job.id)
        case .resume: gated(.backupNow, job: job) { coordinator.resume(job.id) }
        case .retry: gated(.backupNow, job: job) { coordinator.retry(job.id) }
        case .unlock: gated(.backupContinue, job: job) { coordinator.backUpNow(job.id) }
        case .openSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .editServer:
            editingServer = try? dependencies.fileServers.fetch(id: job.connectionId)
        }
    }

    private func backUpNow(_ job: BackupJob) {
        gated(.backupNow, job: job) { coordinator.backUpNow(job.id) }
    }

    /// FS-27 §3.2 Backup row: runs `start`, or opens the Unlock sheet with
    /// the job's server in its line (`Backup to NAS Home is paused…`) and
    /// `start` as what runs once ShotDex is unlocked.
    private func gated(_ action: PaidAction, job: BackupJob, start: @escaping @MainActor () -> Void) {
        let server = dependencies.fileServerCatalog.servers.first { $0.id == job.connectionId }?.name
        Task {
            await dependencies.access.runPaid(action, subject: server, present: { unlockRequest = $0 }) { start() }
        }
    }

    private func openForm(editing job: BackupJob?) {
        let open = { form = BackupFormModel(database: dependencies.database, store: dependencies.backups, servers: dependencies.fileServers, editing: job) }
        // Editing a job is free (its settings are the user's); a new one is
        // a backup (FS-27 §3.2): asked before the form, not after it is filled.
        guard job == nil else { return open() }
        Task {
            await dependencies.access.runPaid(.backupCreateJob, present: { unlockRequest = $0 }) { open() }
        }
    }
}

struct BackupJobRoute: Hashable {
    let jobId: String
}

extension BackupFormModel: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

/// One job: source → connection, folder and content, a bar while there is
/// one, the status lines and the one action that fits (board `PH_Backup`).
struct BackupJobCard: View {
    let job: BackupJob
    var isSelected = false
    var perform: (BackupStatusText.Action) -> Void

    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.appAccent) private var accent

    var body: some View {
        let info = BackupJobInfo(job: job, dependencies: dependencies)
        let status = info.status
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            HStack(spacing: AppTheme.Spacing.sm) {
                // One line where it fits; on the Duo cover the destination
                // drops to its own line rather than cutting either name.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        Label(info.sourceName, systemImage: info.sourceImage).fixedSize()
                        Image(systemName: "arrow.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        Label(info.connectionName, systemImage: "server.rack").fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Label(info.sourceName, systemImage: info.sourceImage).lineLimit(1)
                        HStack(spacing: AppTheme.Spacing.xs) {
                            Image(systemName: "arrow.turn.down.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            Label(info.connectionName, systemImage: "server.rack").lineLimit(1)
                        }
                    }
                }
                .labelStyle(BackupTitleLabelStyle())
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .font(.headline)
            Text(info.subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let fraction = status.fraction {
                ProgressView(value: fraction)
            }
            HStack(alignment: .center, spacing: AppTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(status.tone.color)
                    Text(status.detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                if let action = status.action {
                    Button {
                        perform(action)
                    } label: {
                        Text(action.title).frame(minHeight: AppTheme.Size.minTouch - 14)
                    }
                    .buttonStyle(.bordered)
                    // Every card has one; none of them is the screen's main
                    // action, so none gets the accent (DESIGN.md §3.1).
                    .tint(.primary)
                    .buttonBorderShape(.capsule)
                    // 44pt to the finger everywhere; drawn that big where there is room.
                    .controlSize(sizeClass == .regular ? .large : .regular)
                    .contentShape(Capsule().inset(by: -6))
                }
            }
        }
        .padding(AppTheme.Spacing.lg)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle.app(AppTheme.Radius.lg))
        .overlay {
            if isSelected {
                RoundedRectangle.app(AppTheme.Radius.lg).strokeBorder(accent, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle.app(AppTheme.Radius.lg))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(info.sourceName) → \(info.connectionName), \(status.title), \(status.detail)")
    }
}

/// Names and the status text of a job, read from the coordinator and stores.
@MainActor
struct BackupJobInfo {
    let sourceName: String
    let sourceImage: String
    let connectionName: String
    let subtitle: String
    let status: BackupStatusText

    init(job: BackupJob, dependencies: AppDependencies) {
        let coordinator = dependencies.backupCoordinator
        if job.sourceId == PhotoLibrarySource.id {
            sourceName = String(localized: "Photos Library", comment: "Backup source: the Photos library")
            sourceImage = "photo.on.rectangle"
        } else {
            let source = (try? SourceStore(database: dependencies.database).sources())?.first { $0.id == job.sourceId }
            sourceName = source?.name ?? String(localized: "Source", comment: "Backup: a source whose name is unknown")
            sourceImage = switch source?.kind {
            case "drive": "externaldrive"
            case "server": "server.rack"
            default: "folder"
            }
        }
        connectionName = dependencies.fileServerCatalog.servers.first { $0.id == job.connectionId }?.name
            ?? String(localized: "Server", comment: "Backup: a connection whose name is unknown")
        let content = switch job.settings.content {
        case .photosAndVideos: String(localized: "Photos & videos, full size", comment: "Backup card: what the job copies")
        case .photosOnly: String(localized: "Photos only", comment: "Backup card: what the job copies")
        case .videosOnly: String(localized: "Videos only", comment: "Backup card: what the job copies")
        }
        subtitle = "\(job.folder) · \(content)"
        status = BackupStatusText.make(BackupStatusText.Input(
            state: coordinator.states[job.id] ?? BackupJobState(jobId: job.id),
            progress: coordinator.runningJobId == job.id ? coordinator.progress[job.id] : nil,
            backedUpItems: coordinator.backedUpItems[job.id] ?? 0,
            connectionName: connectionName,
            sourceName: sourceName,
            bytesPerSecond: coordinator.bytesPerSecond[job.id],
            holdsForUnlock: dependencies.access.holdsPaidWork
        ))
    }
}

extension BackupStatusText.Tone {
    var color: Color {
        switch self {
        case .ok: .green
        case .active: .secondary
        case .waiting: .secondary
        case .attention: .orange
        }
    }
}

/// Icon in secondary, name in primary — the card title's two names.
private struct BackupTitleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            configuration.icon.foregroundStyle(.secondary)
            configuration.title
        }
    }
}

/// On iPad the form is a form sheet of at most 700×640 over the frame
/// (FS-21 AC-70, board `IP_BackupNew`) — a page-sized sheet covered the
/// whole content column; Organize scrolls into view. Phones and compact
/// windows keep the full-height sheet.
private struct BackupSheetSizing: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The Duo's inner display is regular but 669pt tall: it keeps the page sheet.
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        // The Duo inner display and accessibility text sizes keep the page sheet.
        if #available(iOS 18.0, *), sizeClass == .regular, isDuoInner || dynamicTypeSize.isAccessibilitySize {
            content.presentationSizing(.page)
        } else if #available(iOS 18.0, *), sizeClass == .regular {
            content
                .frame(idealWidth: Self.width, maxWidth: Self.width, idealHeight: Self.height, maxHeight: Self.height)
                .presentationSizing(.fitted)
        } else {
            content.presentationDetents([.large])
        }
    }

    private static let width: CGFloat = 700
    private static let height: CGFloat = 640
}
