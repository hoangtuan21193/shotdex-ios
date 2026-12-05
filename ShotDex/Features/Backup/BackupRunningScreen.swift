import SwiftUI

/// One job in detail (FS-22.02 §5, board `PH_BackupRunning` 6/6): progress,
/// Pause, the watching line, the file in flight, totals, photos already at
/// the destination (FS-22.05 §5), files not copied and the backed-up files.
/// On iPad it is the right-hand pane of the list.
struct BackupRunningScreen: View {
    let jobId: String
    var isEmbedded = false
    /// Edit beside Back Up Now in the iPad pane (board `IP_Backup`); the
    /// list owns the form.
    var onEdit: (() -> Void)?

    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var keepsScreenOn = false
    /// The Unlock sheet for Back Up Now, Resume or Retry after the free week.
    @State private var unlockRequest: UnlockRequest?

    private var coordinator: BackupCoordinator { dependencies.backupCoordinator }
    private var job: BackupJob? { coordinator.jobs.first { $0.id == jobId } }

    var body: some View {
        if let job {
            content(job)
        } else {
            ContentUnavailableView(String(localized: "Backup Deleted", comment: "Backup detail: the job is gone"), systemImage: "clock.arrow.circlepath")
        }
    }

    private func content(_ job: BackupJob) -> some View {
        let info = BackupJobInfo(job: job, dependencies: dependencies)
        let state = coordinator.states[job.id] ?? BackupJobState(jobId: job.id)
        let progress = coordinator.runningJobId == job.id ? coordinator.progress[job.id] : nil
        let failed = (try? dependencies.backups.failedEntries(jobId: job.id)) ?? []
        let duplicates = (try? dependencies.backups.duplicateCount(jobId: job.id)) ?? 0
        return List {
            Section {
                header(job, info: info, state: state, progress: progress)
            }
            if #unavailable(iOS 26.0) {
                Section {
                    Toggle(String(localized: "Keep Screen On", comment: "Backup detail switch: hold the screen awake while copying (before iOS 26)"), isOn: $keepsScreenOn)
                }
            }
            if let progress, let file = progress.currentFile {
                DarkroomSection(String(localized: "Now", comment: "Backup detail section: the file being copied")) {
                    LabeledContent {
                        EmptyView()
                    } label: {
                        // The kind of file in flight (board `IP_BackupRunning`).
                        Label {
                            // A file name, not a readout: proportional, cut in the middle
                            // so the extension stays (one line except at AX sizes).
                            Text(file)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                                .truncationMode(.middle)
                            Text(phaseText(progress.phase)).font(.footnote).foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: Self.isVideoFile(file) ? "video" : "photo")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if isEmbedded, let progress, progress.total > 0 {
                // The pane draws the run's numbers as a 2×2 grid (board
                // `IP_BackupRunning`); the phone keeps its rows.
                Section {
                    totalsGrid(progress)
                        .listRowInsets(EdgeInsets())
                }
            }
            // The pane's grid already holds the numbers: no empty section.
            if !(isEmbedded && (progress?.total ?? 0) > 0) || duplicates > 0 {
            Section {
                if !(isEmbedded && (progress?.total ?? 0) > 0) {
                    totals(state: state, progress: progress, backedUp: coordinator.backedUpItems[job.id] ?? 0)
                }
                if duplicates > 0 {
                    NavigationLink {
                        BackupDuplicatesScreen(jobId: job.id, connectionName: info.connectionName)
                    } label: {
                        readout(String(localized: "Already on \(info.connectionName)", comment: "Backup detail row: photos skipped because the same file is already at the destination, e.g. 'Already on NAS Home'"),
                                duplicates.formatted())
                    }
                }
            }
            }
            Section {
                if !failed.isEmpty {
                    NavigationLink {
                        BackupFailedFilesScreen(entries: failed) { gated(.backupNow, job: job) { coordinator.retry(job.id) } }
                    } label: {
                        Label(String(localized: "\(failed.count) Files Not Copied", comment: "Backup detail row: files that failed"), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.primary)
                    }
                    .tint(.orange)
                }
                NavigationLink {
                    BackupFilesScreen(jobId: job.id)
                } label: {
                    LabeledContent(String(localized: "Backed-Up Files", comment: "Backup detail row: the list of copied files"),
                                   value: String(localized: "Show", comment: "Backup detail: open the list"))
                }
            } footer: {
                Text(footnote(state: state, progress: progress))
            }
        }
        .listStyle(.insetGrouped)
        .darkroomList()
        .safeAreaInset(edge: .top, spacing: 0) {
            if isEmbedded { embeddedHeader(job, info: info) }
        }
        .navigationTitle(isEmbedded ? "" : "\(info.sourceName) → \(info.connectionName)")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: keepsScreenOn) { _, on in
            var updated = job
            updated.settings.keepsScreenOn = on
            try? dependencies.backups.update(updated)
            coordinator.keepScreenOnChanged(job.id, on: on)
        }
        .onAppear { keepsScreenOn = job.settings.keepsScreenOn }
        .unlockSheet(item: $unlockRequest)
    }

    /// FS-27 §3.2 Backup row: runs `start`, or opens the Unlock sheet naming
    /// the job's server, with `start` as what runs after the purchase.
    private func gated(_ action: PaidAction, job: BackupJob, start: @escaping @MainActor () -> Void) {
        let server = dependencies.fileServerCatalog.servers.first { $0.id == job.connectionId }?.name
        Task {
            await dependencies.access.runPaid(action, subject: server, present: { unlockRequest = $0 }) { start() }
        }
    }

    /// The pane's title row above the card, Back Up Now and Edit at its end
    /// (board `IP_Backup`).
    @ViewBuilder
    private func embeddedHeader(_ job: BackupJob, info: BackupJobInfo) -> some View {
        let title = VStack(alignment: .leading, spacing: 2) {
            Text("\(info.sourceName) → \(info.connectionName)").font(.title3.weight(.semibold))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Text(info.subtitle).font(.footnote).foregroundStyle(.secondary)
        }
        let buttons = HStack {
            Button { gated(.backupNow, job: job) { coordinator.backUpNow(job.id) } } label: {
                Label(String(localized: "Back Up Now", comment: "Backup: compare the source now"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            // New Backup is the screen's accent button (DESIGN.md §3.1).
            .tint(.primary)
            if let onEdit {
                Button(String(localized: "Edit", comment: "Backup: edit a job"), action: onEdit)
                    .buttonStyle(.bordered)
                    .tint(.primary)
            }
        }
        // The buttons go under the title where one row would crush it.
        ViewThatFits(in: .horizontal) {
            HStack {
                title
                Spacer()
                buttons
            }
            VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                title
                buttons
            }
        }
        .controlSize(.large)
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.vertical, AppTheme.Spacing.sm)
        .background(DarkroomTheme.background)
    }

    /// The pane's Pause/Resume label: the board's 140 wide button
    /// (`IP_Backup`) less the capsule's inset; 30 high inside it makes 44.
    private static let paneActionWidth: CGFloat = 112
    private static let paneLabelHeight: CGFloat = 30

    private static func isVideoFile(_ name: String) -> Bool {
        ["mov", "mp4", "m4v", "avi", "mts"].contains((name as NSString).pathExtension.lowercased())
    }

    private func header(_ job: BackupJob, info: BackupJobInfo, state: BackupJobState, progress: BackupProgress?) -> some View {
        let status = info.status
        let percent = Int(((status.fraction ?? (state.status == .watching ? 1 : 0)) * 100).rounded())
        // Held for ShotDex Unlock: the card's `Paused` words, not "Up to date".
        let isHeld = status.action == .unlock
        let watching = !isHeld && (state.status == .watching || state.status == .uploading)
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            if watching {
                HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
                    Text(state.status == .uploading && progress?.isFirstRun == false
                         ? String(localized: "\(progress?.total ?? 0) new", comment: "Backup detail: new files being copied")
                         : "\(percent)%")
                        .font(DarkroomTheme.figure(.largeTitle))
                    Text(state.status == .watching
                         ? String(localized: "Up to date in \(job.folder)", comment: "Backup detail: nothing left to copy")
                         : String(localized: "Backing up to \(job.folder)", comment: "Backup detail: where files go"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                // Waiting, paused or stopped: the same words as the card.
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(status.tone.color == .secondary ? Color.primary : status.tone.color)
                    Text(status.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if watching || status.fraction != nil {
                ProgressView(value: status.fraction ?? (state.status == .watching ? 1 : 0))
            }
            if isEmbedded {
                // The pane: Pause at its own width with the watching line
                // beside it (board `IP_Backup`).
                let action = status.action.map { action in
                    actionButton(action, job: job)
                        .fixedSize()
                        // Beside the list, New Backup is the screen's one
                        // accent button (DESIGN.md §3.1); the phone's
                        // pushed detail keeps Pause in accent.
                        .tint(.primary)
                }
                // The watching line goes under Pause where the row is short
                // of room (large text).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: AppTheme.Spacing.lg) {
                        action
                        if watching { watchingLine }
                    }
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                        action
                        if watching { watchingLine }
                    }
                }
            } else {
                if let action = status.action {
                    actionButton(action, job: job)
                        // Pushed full width on the Duo's inner display (867pt) the
                        // capsule ran 800pt across; a phone's width is the cap.
                        .frame(maxWidth: 400)
                }
                if watching { watchingLine }
            }
        }
        .padding(.vertical, AppTheme.Spacing.xs)
    }

    /// Full width with a 44pt label on a phone; the pane's button is drawn
    /// 44 high overall, like the card's (board `IP_Backup`).
    private func actionButton(_ action: BackupStatusText.Action, job: BackupJob) -> some View {
        Button {
            switch action {
            case .pause: coordinator.pause(job.id)
            case .resume: gated(.backupNow, job: job) { coordinator.resume(job.id) }
            case .retry: gated(.backupNow, job: job) { coordinator.retry(job.id) }
            case .unlock: gated(.backupContinue, job: job) { coordinator.backUpNow(job.id) }
            case .openSettings:
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            case .editServer: break
            }
        } label: {
            if isEmbedded {
                // The pane draws it 140×44 overall (board `IP_Backup`): the
                // bordered capsule adds its own inset around this label.
                Label(action.title, systemImage: action == .pause ? "pause" : action == .unlock ? "lock" : "play")
                    .frame(width: Self.paneActionWidth, height: Self.paneLabelHeight)
            } else {
                Label(action.title, systemImage: action == .pause ? "pause" : action == .unlock ? "lock" : "play")
                    .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch)
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .contentShape(Capsule().inset(by: isEmbedded ? -7 : 0))
    }

    private var watchingLine: some View {
        Label {
            Text(String(localized: "Watching · new photos back up as they appear", comment: "Backup detail: the job keeps watching its source"))
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "eye").foregroundStyle(.green)
        }
        .font(.footnote)
    }

    /// Backed Up · Size over Speed · Time Left, the pane's run numbers
    /// (board `IP_BackupRunning`); one column at accessibility sizes, where
    /// two would cut the values.
    @ViewBuilder
    private func totalsGrid(_ progress: BackupProgress) -> some View {
        let cells = runNumbers(progress)
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                    if index > 0 { DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth) }
                    totalsCell(cell)
                }
            }
        } else {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(stride(from: 0, to: cells.count, by: 2)), id: \.self) { start in
                    if start > 0 { DarkroomTheme.hairline.frame(height: DarkroomTheme.hairlineWidth) }
                    GridRow {
                        totalsCell(cells[start])
                            .overlay(alignment: .trailing) {
                                DarkroomTheme.hairline.frame(width: DarkroomTheme.hairlineWidth)
                            }
                        if start + 1 < cells.count { totalsCell(cells[start + 1]) } else { Color.clear }
                    }
                }
            }
        }
    }

    private func totalsCell(_ cell: (label: String, value: String)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(cell.label)
                .font(DarkroomTheme.label(.caption2))
                .tracking(DarkroomTheme.labelTracking)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text(cell.value).font(DarkroomTheme.figure(.title3))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppTheme.Spacing.lg)
        .padding(.vertical, AppTheme.Spacing.md)
        .accessibilityElement(children: .combine)
    }

    /// Backed Up · Size · Speed · Time Left of a run with numbers, for the
    /// phone's rows and the pane's grid alike. Speed and Time Left only once
    /// the speed is known.
    private func runNumbers(_ progress: BackupProgress) -> [(label: String, value: String)] {
        var cells: [(label: String, value: String)] = [
            (String(localized: "Backed Up", comment: "Backup detail row"),
             String(localized: "\(progress.done.formatted()) of \(progress.total.formatted())", comment: "Backup detail: files done of files")),
            (String(localized: "Size", comment: "Backup detail row"),
             String(localized: "\(progress.bytesDone.formatted(.byteCount(style: .file))) of \(progress.bytesTotal.formatted(.byteCount(style: .file)))",
                    comment: "Backup detail: bytes copied of bytes to copy, e.g. 18.4 GB of 52.1 GB")),
        ]
        if let rate = coordinator.bytesPerSecond[jobId] {
            let minutes = max(1, Int((Double(progress.bytesTotal - progress.bytesDone) / rate / 60).rounded()))
            cells.append((String(localized: "Speed", comment: "Backup detail row"), "\(Int64(rate).formatted(.byteCount(style: .file)))/s"))
            cells.append((String(localized: "Time Left", comment: "Backup detail row"),
                          String(localized: "About \(minutes) min", comment: "Backup detail: time left")))
        }
        return cells
    }

    private func totals(state: BackupJobState, progress: BackupProgress?, backedUp: Int) -> some View {
        Group {
            if let progress, progress.total > 0 {
                ForEach(runNumbers(progress), id: \.label) { cell in
                    readout(cell.label, cell.value)
                }
            } else {
                readout(String(localized: "Backed Up", comment: "Backup detail row"),
                        String(localized: "\(backedUp.formatted()) items", comment: "Backup card: how many items are backed up"))
                if let checked = state.lastCheckedAt {
                    readout(String(localized: "Last Checked", comment: "Backup detail row"),
                            Date(timeIntervalSince1970: TimeInterval(checked)).formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
    }

    /// A row whose value is a readout — a count, a size, a time — in the
    /// Darkroom mono face (DESIGN.md §2a).
    private func readout(_ label: String, _ value: String) -> some View {
        LabeledContent {
            // Subheadline: a date in the mono face at body size crowds the label.
            Text(value).darkroomValue(.subheadline).multilineTextAlignment(.trailing)
        } label: {
            Text(label)
        }
    }

    private func phaseText(_ phase: BackupProgress.Phase?) -> String {
        switch phase {
        case .downloading: String(localized: "Downloading from iCloud", comment: "Backup detail: the original is being fetched")
        case .verifying: String(localized: "Checking", comment: "Backup detail: the copy is read back and compared")
        default: String(localized: "Uploading", comment: "Backup detail: the file is being sent")
        }
    }

    private func footnote(state: BackupJobState, progress: BackupProgress?) -> String {
        if #available(iOS 26.0, *) {
            let left = (progress?.total ?? 0) - (progress?.done ?? 0)
            let base = String(localized: "Keeps running when you leave ShotDex. If iOS stops it, the backup resumes from the last file it finished — nothing is copied twice.", comment: "Backup detail footnote, iOS 26")
            return left > 20 ? base + " " + String(localized: "Leave ShotDex open to finish faster.", comment: "Backup detail: a long queue goes faster with the app open") : base
        }
        return String(localized: "Runs while ShotDex is open, and in the background when iOS allows. If it stops, the backup resumes from the last file it finished — nothing is copied twice.", comment: "Backup detail footnote, before iOS 26")
    }
}

/// Files that were not copied, with why, and Retry (FS-22.02 §2).
struct BackupFailedFilesScreen: View {
    let entries: [BackupLedgerEntry]
    var retry: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(entries, id: \.id) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text((entry.resourceKey as NSString).lastPathComponent.split(separator: ":").last.map(String.init) ?? entry.resourceKey)
                        Text(entry.lastError ?? "").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text(String(localized: "Each file is tried on the next three runs. Retry tries them all again now.", comment: "Files Not Copied footer"))
            }
            Section {
                Button(String(localized: "Retry", comment: "Backup: try the failed files again")) {
                    retry()
                    dismiss()
                }
            }
        }
        .darkroomList()
        .navigationTitle(String(localized: "Files Not Copied", comment: "Screen title"))
    }
}

/// Photos not copied because the same file was already in the destination
/// folder — from another phone or put there earlier — with where it is
/// (FS-22.05 §5).
struct BackupDuplicatesScreen: View {
    let jobId: String
    let connectionName: String
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        let entries = (try? dependencies.backups.duplicateEntries(jobId: jobId)) ?? []
        List {
            Section {
                ForEach(entries, id: \.id) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.localName ?? ((entry.remotePath ?? "") as NSString).lastPathComponent)
                        Text(entry.remotePath ?? "").font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                }
            } footer: {
                Text(String(localized: "The same file is already in this folder, so these weren't copied again.", comment: "Already on list footer"))
            }
        }
        .darkroomList()
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(String(localized: "Nothing Skipped", comment: "Already on list empty state"), systemImage: "doc.on.doc")
            }
        }
        .navigationTitle(String(localized: "Already on \(connectionName)", comment: "Screen title: photos already at the destination, e.g. 'Already on NAS Home'"))
    }
}

/// The newest backed-up files and where each went.
struct BackupFilesScreen: View {
    let jobId: String
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        let entries = (try? dependencies.backups.handledEntries(jobId: jobId)) ?? []
        List(entries, id: \.id) { entry in
            VStack(alignment: .leading, spacing: 2) {
                Text(((entry.remotePath ?? "") as NSString).lastPathComponent)
                Text(entry.remotePath ?? "").font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
        }
        .darkroomList()
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(String(localized: "Nothing Backed Up Yet", comment: "Backed-Up Files empty state"), systemImage: "tray")
            }
        }
        .navigationTitle(String(localized: "Backed-Up Files", comment: "Screen title"))
    }
}
