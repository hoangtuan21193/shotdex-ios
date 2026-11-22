import Observation
import SwiftUI

/// How far the On Server check has come, for the sidebar foot (FS-19.07 §7,
/// user 2026-11-08: "no progress anywhere"): the first server source's
/// counts, on the folder the smart albums ask about when they agree on one,
/// read off the main actor once per batch of the check — not per
/// frame. Shown while a pass runs, something waits, or photos are left.
@MainActor
@Observable
final class MacOnServerStatus {
    private(set) var line: String?
    private(set) var fraction: Double?
    private(set) var isIncomplete = false
    /// The check waits on something (Wi-Fi, power, a server): not progress.
    private(set) var isWaiting = false
    @ObservationIgnored private var readGeneration = -1

    func refresh(check: OnServerCheck, database: AppDatabase) async {
        guard check.generation != readGeneration else { return }
        readGeneration = check.generation
        let (source, queries) = await Task.detached(priority: .utility) {
            ((try? SourceStore(database: database).sources())?.first(where: { $0.kind == "server" }),
             ((try? SmartAlbumStore(database: database).fetchAllOrdered()) ?? []).map(\.query))
        }.value
        guard let source else {
            line = nil
            fraction = nil
            isIncomplete = false
            isWaiting = false
            return
        }
        let sourceId = source.id
        // The folder the smart albums ask about, so the count is the album's (FS-19.07 §7).
        let folder = OnServerProgressLine.albumFolder(queries, sourceId: sourceId)
        // The same read a smart album over this source asks for: one at a time, shared.
        guard let progress = await OnServerReadGate.shared.value("progress:\(sourceId):\(folder ?? "")", database: database, {
            try OnServerProgressQueries(database: database).progress(sourceId: sourceId, folder: folder)
        }) else { return }
        let (id, name) = (source.id, source.name)
        let wait = check.waits[id] ?? (progress.checked < progress.total ? check.photosWait : nil)
        line = OnServerProgressLine.lines(.init(progress: progress, wait: wait, finishedAt: check.finishedAt,
                                                sourceName: name, folder: folder, thisDevice: .mac)).first
        fraction = progress.total > 0 ? min(1, Double(progress.checked) / Double(progress.total)) : nil
        isIncomplete = progress.checked < progress.total
        isWaiting = wait != nil
    }

    func isShown(_ check: OnServerCheck) -> Bool {
        line != nil && (isIncomplete || check.isRunning || !check.waits.isEmpty || check.photosWait != nil)
    }
}

/// The sidebar foot's frame while the On Server check has work: `Checking
/// On Server`, its percentage and a bar; the words a smart album shows —
/// `Checking · 1,240 of 23,904 · 38 GB to download`, or what it waits for —
/// in the tooltip and to VoiceOver, since a stacked frame has one line
/// (AC-71). A click opens Activity.
struct MacOnServerFoot: View {
    let status: MacOnServerStatus
    let open: () -> Void

    var body: some View {
        let hint = String(localized: "Show what runs in Activity", comment: "Mac sidebar foot: tooltip, opens Activity on its Background list")
        Button(action: open) {
            MacFootFrame {
                Text("Checking On Server", comment: "Mac sidebar foot: the on-server check is matching photos with server files")
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                if status.isWaiting {
                    // What it waits for is in the tooltip ("Waiting for Wi-Fi").
                    Text("Waiting", comment: "Mac sidebar foot: the on-server check waits on Wi-Fi, power or a server")
                        .foregroundStyle(.secondary).fixedSize()
                } else if let fraction = status.fraction {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(.secondary).fixedSize()
                }
            } bar: {
                MacFootBar(fraction: status.fraction)
            }
        }
        .buttonStyle(.plain)
        .help([status.line, hint].compactMap { $0 }.joined(separator: "\n"))
        // One element, read once: the visible percent or "Waiting" is the value, not a second child.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Checking On Server", comment: "Mac sidebar foot: the on-server check is matching photos with server files"))
        // Never empty: the smart album's words, else the percentage, else what it is doing.
        .accessibilityValue(status.line
                            ?? status.fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) }
                            ?? (status.isWaiting
                                ? String(localized: "Waiting", comment: "Mac sidebar foot: the on-server check waits on Wi-Fi, power or a server")
                                : String(localized: "Checking…", comment: "Mac sidebar foot: VoiceOver, the on-server check runs with no count yet")))
        .accessibilityAddTraits([.isButton, .updatesFrequently])
    }
}
