import AppKit
import Foundation
import Observation

/// What came of an export, said in the toolbar.
enum MacExportNote: Equatable {
    /// Writing now: the toolbar offers Stop.
    case running(String)
    case written(URL)
    /// Save as Copy of a photo that is only in Photos: a new picture there.
    case addedToPhotos(String)
    case skipped(String)
    case failed(String)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// Exports running now, for Activity › Background (FS-18.03 §4: progress is
/// in Activity, never modal).
@MainActor
@Observable
final class MacExportActivity {
    struct Run: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var detail: String
        /// The photo's file name, for the line a failure leaves.
        var name = ""
        /// Ended without a file: kept, so a failure on a photo the user has
        /// left is still said somewhere.
        var failed = false
        /// Finished and kept, so a run the user walked away from still says
        /// how it went (Resize).
        var finished = false
        /// A Resize run: one at a time.
        var isResize = false
    }

    private(set) var runs: [Run] = []

    /// The last Save and Export: what the window's toolbar says of it until
    /// it is dismissed. It outlives the sheet and the photo it was opened on.
    private(set) var photoNote: MacExportNote?
    @ObservationIgnored private var photoTask: Task<Void, Never>?
    /// One Save and Export at a time.
    var isExportingPhoto: Bool { photoNote?.isRunning == true }

    /// A Resize run is still writing or removing.
    var isResizing: Bool { runs.contains { $0.isResize && !$0.failed && !$0.finished } }

    /// Save and Export or Resize has a file under way: Quit asks (FS-18.03 §4).
    var isWriting: Bool { runs.contains { !$0.failed && !$0.finished } }

    /// How each run under way is stopped, by run.
    @ObservationIgnored private var stops: [UUID: () -> Void] = [:]

    /// Stop and Quit: every run is told to stop, then waited for so its part
    /// file is gone — `limit` at most, so Quit always answers.
    func stopAll(limit: Duration = .seconds(10)) async {
        let deadline = ContinuousClock.now + limit
        for run in runs { stops[run.id]?() }
        while isWriting, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(50)) }
        // Timed out: they no longer hold the quit.
        runs.removeAll { !$0.failed && !$0.finished }
    }

    /// Runs one Save and Export. False when one is still writing.
    func exportPhoto(title: String, detail: String, name: String, work: @escaping () async -> MacExportNote) -> Bool {
        guard !isExportingPhoto else { return false }
        photoNote = .running(name)
        let id = begin(title: title, detail: detail, name: name) { [weak self] in self?.stopPhotoExport() }
        photoTask = Task {
            let note = await work()
            end(id, note: note)
            photoNote = note
            photoTask = nil
        }
        return true
    }

    /// Stop in the toolbar: the part file is removed, nothing is written.
    func stopPhotoExport() { photoTask?.cancel() }

    func dismissPhotoNote() {
        guard !isExportingPhoto else { return }
        photoNote = nil
    }

    func begin(title: String, detail: String, name: String, isResize: Bool = false, stop: @escaping () -> Void) -> UUID {
        // A new run: older endings have been seen or are moot.
        runs.removeAll { $0.failed || $0.finished }
        var run = Run(title: title, detail: detail, name: name)
        run.isResize = isResize
        runs.append(run)
        stops[run.id] = stop
        return run.id
    }

    /// A run's progress line ("3 of 8").
    func update(_ id: UUID, detail: String) {
        guard let index = runs.firstIndex(where: { $0.id == id }) else { return }
        runs[index].detail = detail
    }

    /// A run that ends with a line of its own to keep: what it did, or what went wrong.
    func finish(_ id: UUID, title: String, detail: String, failed: Bool) {
        guard let index = runs.firstIndex(where: { $0.id == id }) else { return }
        runs[index].title = title
        runs[index].detail = detail
        runs[index].failed = failed
        runs[index].finished = !failed
        stops[id] = nil
    }

    func end(_ id: UUID, note: MacExportNote) {
        stops[id] = nil
        guard let index = runs.firstIndex(where: { $0.id == id }) else { return }
        if case .failed(let words) = note {
            runs[index].failed = true
            runs[index].title = String(localized: "Couldn't export \(runs[index].name)", comment: "Mac Activity › Background: an export failed")
            runs[index].detail = words
        } else {
            runs.remove(at: index)
        }
    }
}

/// ⌘Q while a photo is being written.
@MainActor
enum MacExportQuit {
    /// True: Stop and Quit.
    static func confirms() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Photos are still being saved", comment: "Mac quit: Save and Export or Resize is writing")
        alert.informativeText = String(localized: "Quit now and the photo being written is not saved. Copies already saved stay. Keep Exporting to let it finish.",
                                       comment: "Mac quit: what quitting does to Save and Export or Resize")
        alert.addButton(withTitle: String(localized: "Keep Exporting", comment: "Mac quit: don't quit"))
        alert.addButton(withTitle: String(localized: "Stop and Quit", comment: "Mac quit: stop the export and quit"))
        return alert.runModal() == .alertSecondButtonReturn
    }
}
