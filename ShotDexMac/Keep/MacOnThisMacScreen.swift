import AppKit
import SwiftUI

/// Utilities › On This Mac (board `MAC_OnThisMac`, intent
/// 2026-10-19-keep-offline Q7): the photos on a drive or a server kept on
/// this Mac. On top, the room they take and what is still coming down —
/// Pause, Retry, Remove All…; then the kept photos in day sections. Remove
/// from This Mac deletes the kept copies, never the photos. A page in the
/// main window, not a window of its own (MAC_STYLE: few windows).
struct MacOnThisMacScreen: View {
    let photoMenu: MacPhotoMenu?
    @Binding var showsInspector: Bool
    @Environment(MacDependencies.self) private var dependencies

    @State private var items: [LibraryGridItem] = []
    @State private var failed: [KeptItem] = []
    @State private var keptBytes: Int64 = 0
    @State private var freeSpace: Int64?
    @State private var generation = 0
    @State private var hasLoaded = false
    @State private var selected: Set<String> = []
    @State private var selectionModel: MacSelectionModel?
    @State private var isConfirmingRemoveAll = false
    /// Remove from This Mac asked for these: confirmed first — a copy of a
    /// photo whose drive is unplugged cannot come back until it is plugged in.
    @State private var removing: [String]?
    @State private var isConfirmingRemoveFailed = false
    @State private var loadTask: Task<Void, Never>?

    private var runner: MacKeepRunner { dependencies.keepRunner }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasLoaded, items.isEmpty, failed.isEmpty, runner.pendingCount == 0 {
                ContentUnavailableView {
                    Label(String(localized: "Nothing Kept Yet", comment: "On This Mac empty state title"), systemImage: "arrow.down.circle")
                } description: {
                    Text("Select photos on a drive or server, then choose File › Keep on This Mac…. Kept copies open here when the drive or server is not connected.",
                         comment: "On This Mac empty state: how to keep photos")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if hasLoaded {
                status
                if items.isEmpty {
                    Spacer()
                } else {
                    MacPhotoGrid(items: items, photoLibrary: dependencies.photoLibrary,
                                 asset: { _ in nil }, picture: MacRootWindow.demoPicture,
                                 isNewestFirst: true, onSelection: { ids in
                                     selected = ids
                                     selectionModel?.set(ids)
                                 },
                                 contextMenu: photoMenu.map { menu in { menu.menu(for: $0, includesHide: false) } },
                                 markKey: photoMenu.map { menu in { [selectionModel] in menu.markKey($0, ids: selectionModel?.ids ?? []) } },
                                 generation: generation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(MacSidebarItem.onThisMac.title)
        .navigationSubtitle(subtitle)
        .toolbar {
            // As every Library place: the history arrows, not built yet.
            ToolbarItemGroup(placement: .navigation) {
                Button { } label: { Label(String(localized: "Back", comment: "Mac toolbar"), systemImage: "chevron.left") }
                    .disabled(true)
                Button { } label: { Label(String(localized: "Forward", comment: "Mac toolbar"), systemImage: "chevron.right") }
                    .disabled(true)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ForEach(MacPhotoMenu.shareServices, id: \.title) { service in
                        Button(service.menuItemTitle) { photoMenu?.share(Array(selected), with: service) }
                    }
                } label: {
                    Label(String(localized: "Share", comment: "Mac toolbar"), systemImage: "square.and.arrow.up")
                }
                .menuIndicator(.hidden)
                .help(selected.isEmpty ? String(localized: "Select photos to share", comment: "Mac toolbar: Share is off with nothing selected")
                                       : String(localized: "Share", comment: "Mac toolbar"))
                .disabled(selected.isEmpty)
                Button { showsInspector.toggle() } label: {
                    Label(showsInspector ? String(localized: "Hide Inspector", comment: "Mac toolbar")
                                         : String(localized: "Show Inspector", comment: "Mac toolbar"),
                          systemImage: "sidebar.right")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                // Plain, not the prominent capsule: a destructive command never is (MAC_STYLE v2).
                Button(MacOnThisMacScreen.removeTitle, action: askToRemoveSelected)
                    .help(selected.isEmpty
                          ? String(localized: "Select kept photos to remove their copies from this Mac", comment: "On This Mac: Remove is off with nothing selected")
                          : String(localized: "Remove the kept copies of the selected photos from this Mac. The photos stay on their drive or server.",
                                   comment: "On This Mac: what Remove from This Mac does"))
                    .disabled(selected.isEmpty)
            }
        }
        .inspector(isPresented: $showsInspector) {
            Group {
                if let selectionModel, let photoMenu {
                    MacSelectionInspector(selection: selectionModel, menu: photoMenu, picture: MacRootWindow.demoPicture)
                }
            }
            .inspectorColumnWidth(MacWindowMetrics.inspectorWidth)
        }
        .confirmationDialog(String(localized: "Remove every kept copy from this Mac?", comment: "On This Mac: confirm Remove All"),
                            isPresented: $isConfirmingRemoveAll) {
            Button(String(localized: "Remove All from This Mac", comment: "On This Mac: delete every kept copy"), role: .destructive) {
                runner.removeAll()
            }
        } message: {
            Text("The kept copies are removed from this Mac. The photos stay on their drives and servers and open again when those are connected.",
                 comment: "On This Mac: what Remove All does")
        }
        .confirmationDialog(removeQuestion, isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { ids in
            Button(MacOnThisMacScreen.removeTitle, role: .destructive) { remove(ids) }
        } message: { _ in
            Text("The photos stay on their drive or server. You can’t open them here while it’s disconnected.",
                 comment: "On This Mac: what removing kept copies means")
        }
        .confirmationDialog(String(AttributedString(localized: "Remove ^[\(failed.count) failed item](inflect: true) from this list?",
                                                    comment: "On This Mac: confirm Remove Failed").characters),
                            isPresented: $isConfirmingRemoveFailed) {
            Button(String(localized: "Remove Failed", comment: "On This Mac: drop the kept items that could not download"), role: .destructive) {
                let ids = failed.map(\.id)
                runner.remove(ids: ids)
                MacDependencies.showToast(String(AttributedString(localized: "Removed ^[\(ids.count) failed item](inflect: true)",
                                                                  comment: "Mac toast after Remove Failed").characters))
            }
        } message: {
            Text("Their photos stay on their drive or server. Items waiting for a drive to be plugged in are removed too; keep them again any time.",
                 comment: "On This Mac: what Remove Failed does")
        }
        .focusedSceneValue(\.macOnThisMac, MacOnThisMacTarget(count: selected.count, remove: askToRemoveSelected))
        .task {
            if selectionModel == nil { selectionModel = MacSelectionModel(database: dependencies.database) }
        }
        // Every finished download, removal and failure.
        .task(id: runner.revision) { reload() }
        .onDisappear { loadTask?.cancel() }
    }

    /// Text under the card's 16pt glyph and its 10pt gap (board `MAC_OnThisMac`).
    private static let cardIndent: CGFloat = 26

    static var removeTitle: String {
        String(localized: "Remove from This Mac", comment: "Mac: delete the kept copies of the selected photos (never the photos)")
    }

    // MARK: Status

    /// Room taken and free; downloads with Pause; failures with Retry; Remove All….
    private var status: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.down.circle")
                    .accessibilityHidden(true)
                    .font(.system(size: 16))
                    .foregroundStyle(MacTheme.accent)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(roomLine).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text("Kept copies open when their drive or server is not connected, and stay until you remove them. They are left out of Time Machine backups.",
                         comment: "On This Mac: what a kept copy is")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(String(localized: "Remove All…", comment: "On This Mac: delete every kept copy (asks first)"), role: .destructive) {
                    isConfirmingRemoveAll = true
                }
                .buttonStyle(MacPushButtonStyle(isDefault: false))
                .disabled(items.isEmpty && failed.isEmpty && runner.pendingCount == 0)
            }
            if runner.pendingCount > 0 {
                HStack(spacing: 12) {
                    // A pause waits on the user: orange, as the sidebar foot says it (MAC_STYLE v2).
                    Text(progressLabel).font(.system(size: 12)).monospacedDigit().fixedSize()
                        .foregroundStyle(runner.isPaused ? MacTheme.orangeText : Color.primary)
                        .accessibilityHidden(!runner.isPaused)
                    if !runner.isPaused {
                        Group {
                            if let value = runner.progress { ProgressView(value: value) } else { ProgressView() }
                        }
                        .progressViewStyle(.linear)
                        .tint(MacTheme.accent)
                        .frame(minWidth: 120, maxWidth: 320)
                        .accessibilityLabel(progressLabel)
                    }
                    Button(runner.isPaused ? String(localized: "Resume Downloads", comment: "On This iPhone menu")
                                           : String(localized: "Pause Downloads", comment: "On This iPhone menu")) {
                        if !runner.setPaused(!runner.isPaused) { NSSound.beep() }
                    }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    Spacer(minLength: 0)
                }
                .padding(.leading, Self.cardIndent)
            }
            if !failed.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 14)).accessibilityHidden(true)
                    Text(failedLine).frame(maxWidth: .infinity, alignment: .leading)
                    // A photo gone from its source fails on every Retry: it can be let go here.
                    Button(String(localized: "Remove Failed…", comment: "On This Mac: drop the kept items that could not download (asks first)"), role: .destructive) {
                        isConfirmingRemoveFailed = true
                    }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    Button(String(localized: "Retry", comment: "On This iPhone: try the failed downloads again")) {
                        runner.retry(ids: failed.map(\.id))
                    }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                }
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.orangeText)
                .padding(.leading, Self.cardIndent)
                .accessibilityElement(children: .contain)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(MacTheme.fill, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var roomLine: String {
        let kept = String(localized: "\(MacKeepSheet.format(keptBytes)) kept on this Mac", comment: "On This Mac: bytes the kept copies take")
        guard let freeSpace else { return kept }
        return kept + " · " + String(localized: "\(MacKeepSheet.format(freeSpace)) free", comment: "On This Mac: free space on this Mac")
    }

    private var progressLabel: String {
        if runner.isPausedForSpace {
            return String(localized: "Paused · Not enough space on this Mac", comment: "On This Mac: downloads paused because the disk is full")
        }
        return runner.isPaused
            ? String(localized: "Paused · \(runner.pendingCount) waiting", comment: "On This iPhone: downloads paused")
            : String(localized: "Downloading · \(runner.pendingCount) left", comment: "On This iPhone: downloads running")
    }

    /// "2 items couldn't download. The drive isn't connected. Connect it,
    /// then choose Retry." The first reason; Retry tries them all.
    private var failedLine: String {
        let missing = failed.filter { $0.state == .missing }.count
        if missing == failed.count {
            return String(AttributedString(localized: "^[\(missing) kept copy](inflect: true) went missing from this Mac. Choose Retry to download again.",
                                           comment: "On This Mac: kept files deleted outside ShotDex").characters)
        }
        let count = String(AttributedString(localized: "^[\(failed.count) item](inflect: true) couldn’t download.",
                                            comment: "On This Mac: how many keeps failed").characters)
        guard let reason = failed.first(where: { $0.error != nil })?.error else { return count }
        return count + " " + reason
    }

    private var subtitle: String {
        guard !selected.isEmpty else {
            if items.isEmpty { return String(localized: "Nothing kept", comment: "On This Mac subtitle: no kept photos here") }
            return String(AttributedString(localized: "^[\(items.count) item](inflect: true)", comment: "On This Mac subtitle: kept items here").characters)
                + " · " + MacKeepSheet.format(keptBytes)
        }
        let bytes = items.reduce(Int64(0)) { $0 + (selected.contains($1.assetId) ? Int64($1.fileSize ?? 0) : 0) }
        let count = String(localized: "\(selected.count) selected", comment: "Mac toolbar subtitle: photos selected (plural)")
        return bytes > 0 ? count + " · " + MacKeepSheet.format(bytes) : count
    }

    // MARK: Load and act

    private func reload() {
        loadTask?.cancel()
        loadTask = Task { await load() }
    }

    private func load() async {
        let store = runner.store
        let queries = dependencies.libraryQueries
        let read = await Task.detached(priority: .userInitiated) { () -> ([KeptItem], [LibraryGridItem], Int64?) in
            let kept = (try? store.items()) ?? []
            let here = kept.filter { $0.state == .onDevice }.map(\.id)
            let rows = here.isEmpty ? [] : ((try? await queries.gridItems(matchingAll: [], restrictedTo: here, sort: .dateTakenNewest)) ?? [])
            return (kept, rows, KeptFileStore.freeSpace())
        }.value
        guard !Task.isCancelled else { return }
        let (kept, rows, free) = read
        failed = kept.filter { $0.state == .failed || $0.state == .missing }
        keptBytes = kept.filter { $0.state == .onDevice }.reduce(0) { $0 + $1.byteCount }
        freeSpace = free
        hasLoaded = true
        guard rows != items else { return }
        items = rows
        generation += 1
        let present = Set(rows.map(\.assetId))
        if !selected.isSubset(of: present) {
            selected.formIntersection(present)
            selectionModel?.set(selected)
        }
    }

    private var removeQuestion: String {
        let count = removing?.count ?? 0
        return String(AttributedString(localized: "Remove ^[\(count) kept copy](inflect: true) from this Mac?",
                                       comment: "On This Mac: confirm Remove from This Mac").characters)
    }

    private func askToRemoveSelected() {
        guard !selected.isEmpty else { NSSound.beep(); return }
        removing = Array(selected)
    }

    private func remove(_ ids: [String]) {
        runner.remove(ids: ids)
        selected.subtract(ids)
        selectionModel?.set(selected)
        MacDependencies.showToast(ids.count == 1
            ? String(localized: "Removed 1 kept copy from this Mac", comment: "Mac toast after Remove from This Mac, one")
            : String(localized: "Removed \(ids.count) kept copies from this Mac", comment: "Mac toast after Remove from This Mac"))
    }
}

/// Edit › Delete (⌘⌫) while On This Mac is in front: Remove from This Mac.
struct MacOnThisMacTarget {
    var count: Int
    var remove: () -> Void
}

extension FocusedValues {
    @Entry var macOnThisMac: MacOnThisMacTarget?
}

/// Utilities › On This Mac in the sidebar (board `MAC_OnThisMac`): the kept
/// count, or a ring while copies come down. Reads the runner itself, so a
/// download's progress redraws this row and not the sidebar.
struct MacOnThisMacRow<Ground: View>: View {
    let ground: Ground
    @Environment(MacDependencies.self) private var dependencies

    var body: some View {
        let runner = dependencies.keepRunner
        Label {
            HStack {
                Text(MacSidebarItem.onThisMac.title)
                Spacer(minLength: 4)
                if runner.pendingCount > 0, !runner.isPaused {
                    ProgressView(value: runner.progress ?? 0)
                        .progressViewStyle(.circular)
                        .controlSize(.mini)
                        .tint(MacTheme.accent)
                        .accessibilityLabel(String(localized: "Downloading · \(runner.pendingCount) left", comment: "On This iPhone: downloads running"))
                } else if runner.failedCount > 0 {
                    // A keep that failed is not silent: the row says so until it is retried or removed.
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .help(String(AttributedString(localized: "^[\(runner.failedCount) item](inflect: true) couldn’t download.",
                                                      comment: "On This Mac: how many keeps failed").characters))
                        .accessibilityLabel(String(AttributedString(localized: "^[\(runner.failedCount) item](inflect: true) couldn’t download.",
                                                                    comment: "On This Mac: how many keeps failed").characters))
                } else if !runner.keptFiles.isEmpty {
                    MacSidebar.countText(runner.keptFiles.count)
                }
            }
        } icon: {
            MacSidebar.icon(MacSidebarItem.onThisMac.systemImage)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(rowValue(runner))
        .tag(MacSidebarItem.onThisMac)
        .listRowBackground(ground)
    }

    /// "Paused · 3 waiting", "2 items couldn’t download" — what the ring or glyph shows, for VoiceOver.
    private func rowValue(_ runner: MacKeepRunner) -> String {
        var parts: [String] = []
        if runner.pendingCount > 0, runner.isPaused {
            parts.append(String(localized: "Paused · \(runner.pendingCount) waiting", comment: "On This iPhone: downloads paused"))
        }
        if runner.failedCount > 0 {
            parts.append(String(AttributedString(localized: "^[\(runner.failedCount) item](inflect: true) couldn’t download.",
                                                 comment: "On This Mac: how many keeps failed").characters))
        }
        return parts.joined(separator: ", ")
    }
}
