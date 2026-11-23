import Foundation
import SwiftUI

/// Copy to Photos Library for loose photo files dropped on the window
/// (FS-18.01b §5, AC-28): one file after the other into Photos, no source
/// added. While it runs the sidebar foot shows "Copying to Photos · 3 of 20" (the full name does not fit the 220pt sidebar)
/// with a stop button (board `MAC_DropFiles`); a drop while it runs joins
/// the same run. When it ends, the window says so without a dialog (a
/// toast) unless a file failed — that is an alert with the names.
@MainActor
@Observable
final class MacPhotosCopy {
    struct Progress: Equatable {
        var done: Int
        var total: Int
    }

    /// How a run ended, for the window to say.
    struct Outcome: Equatable {
        var copied: Int
        var total: Int
        var failedNames: [String]
        var wasStopped: Bool
    }

    /// The run going now; nil while none is.
    private(set) var progress: Progress?
    private var pending: [URL] = []
    private var failedNames: [String] = []
    private var copied = 0
    private var task: Task<Void, Never>?
    /// Stop was pressed; the file being written finishes first.
    private(set) var isStopping = false
    /// Dropped while a stopped run finishes its last file: the next run's.
    private var afterStop: [URL] = []

    /// The run ended: the window says how.
    var finished: (Outcome) -> Void = { _ in }

    var isRunning: Bool { progress != nil }

    /// `files` go after any already waiting.
    func copy(_ files: [URL], photoLibrary: PhotoLibraryService) {
        guard !files.isEmpty else { return }
        // A run told to stop takes nothing more; these start the next one.
        if isStopping {
            afterStop.append(contentsOf: files)
            return
        }
        pending.append(contentsOf: files)
        if let progress {
            self.progress = Progress(done: progress.done, total: progress.total + files.count)
            return
        }
        copied = 0
        failedNames = []
        isStopping = false
        progress = Progress(done: 0, total: files.count)
        task = Task { await run(photoLibrary) }
    }

    /// Stop after the file being written now; what went in stays in Photos.
    func stop() {
        guard isRunning else { return }
        isStopping = true
        pending.removeAll()
    }

    private func run(_ photoLibrary: PhotoLibraryService) async {
        while !isStopping, !pending.isEmpty {
            let file = pending.removeFirst()
            let isAccessing = file.startAccessingSecurityScopedResource()
            do {
                _ = try await photoLibrary.importFile(at: file, isVideo: LooseFileDrop.isVideo(file))
                copied += 1
            } catch {
                failedNames.append(file.lastPathComponent)
            }
            if isAccessing { file.stopAccessingSecurityScopedResource() }
            if let progress { self.progress = Progress(done: progress.done + 1, total: progress.total) }
        }
        let outcome = Outcome(copied: copied, total: progress?.total ?? copied, failedNames: failedNames,
                              // A stop pressed during the last file stopped nothing.
                              wasStopped: isStopping && copied + failedNames.count < (progress?.total ?? 0))
        pending.removeAll()
        progress = nil
        task = nil
        isStopping = false
        finished(outcome)
        // Files dropped while it stopped: a run of their own.
        let next = afterStop
        afterStop = []
        if !next.isEmpty { copy(next, photoLibrary: photoLibrary) }
    }

    /// The alert for a run where files failed: how many went in, the first
    /// five names that did not (and how many more), whether it was stopped.
    static func failureMessage(_ outcome: Outcome) -> String {
        let shown = Array(outcome.failedNames.prefix(5))
        let more = outcome.failedNames.count - shown.count
        var names = ListFormatter.localizedString(byJoining: shown)
        if more > 0 {
            names = String(localized: "\(names) and \(more) more", comment: "Mac alert: the first files that failed, then how many more")
        }
        var message = String(AttributedString(localized: "^[\(outcome.copied) photo](inflect: true) copied. ShotDex couldn’t copy \(names) into Photos. Check that ShotDex can change your Photos library in System Settings › Privacy & Security › Photos.",
                                              comment: "Mac alert: how many dropped files went into Photos, which did not, and what to check").characters)
        if outcome.wasStopped {
            message += " " + String(localized: "You stopped the copy before the rest.", comment: "Mac alert: Copy to Photos Library was stopped; the files after it were not tried")
        }
        return message
    }

    /// The toast for a run with no failure: "Copied 20 Photos to Photos
    /// Library…", or how far a stopped run got.
    static func toastLine(_ outcome: Outcome) -> String {
        if outcome.wasStopped {
            return String(AttributedString(localized: "Stopped. Copied \(outcome.copied) of ^[\(outcome.total) photo](inflect: true) to Photos Library.",
                                           comment: "Mac toast: Copy to Photos Library stopped by the user; how many of how many went in").characters)
        }
        return String(AttributedString(localized: "Copied ^[\(outcome.copied) photo](inflect: true) to Photos Library. They appear in All Photos as Photos adds them.",
                                       comment: "Mac toast: dropped files went into Photos, and where they show up").characters)
    }
}

/// The sidebar foot's frame for a Copy to Photos Library run: "Copying to
/// Photos", "3 of 20", the stop button, the bar.
struct MacPhotosCopyFoot: View {
    let copy: MacPhotosCopy

    var body: some View {
        let progress = copy.progress ?? .init(done: 0, total: 0)
        let fraction = progress.total > 0 ? Double(progress.done) / Double(progress.total) : nil
        let count = copy.isStopping
            ? String(localized: "Stopping…", comment: "Mac sidebar foot: Copy to Photos Library finishes the file it is writing, then stops")
            : String(localized: "\(progress.done) of \(progress.total)", comment: "Mac sidebar foot: files copied into Photos so far, of how many")
        MacFootFrame {
            Text("Copying to Photos", comment: "Mac sidebar foot: dropped files are being copied into the Photos library")
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(-1)
            Text(count).foregroundStyle(.secondary).fixedSize()
            Button { copy.stop() } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).fixedSize()
                .disabled(copy.isStopping)
                .help(String(localized: "Stop Copying", comment: "Mac sidebar foot: stop Copy to Photos Library; what is copied stays"))
                .accessibilityLabel(String(localized: "Stop Copying", comment: "Mac sidebar foot: stop Copy to Photos Library; what is copied stays"))
        } bar: {
            MacFootBar(fraction: fraction)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Copying to Photos", comment: "Mac sidebar foot: dropped files are being copied into the Photos library"))
        .accessibilityValue(count)
        .accessibilityIdentifier("sidebar.photosCopyFoot")
    }
}
