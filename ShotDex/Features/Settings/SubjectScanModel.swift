import Foundation
import SwiftUI

/// Drives the opt-in people-and-pets scan from Settings: starts it, reports
/// how far it got, and cancels it.
///
/// The scan is a user action rather than part of indexing, because it is the
/// one pass in the app that decodes whole images. Indexing reads EXIF headers
/// and nothing else, and folding Vision into it would turn a cheap header read
/// into a full decode of every photo in the library.
@MainActor
@Observable
final class SubjectScanModel {
    private let pipeline: SubjectScanPipeline
    private let store: MetadataStore
    private let allowNetwork: @Sendable () -> Bool

    private(set) var progress: SubjectScanProgress?
    private(set) var scannedCount = 0
    private(set) var totalCount = 0
    private var task: Task<Void, Never>?
    /// The switch went back on while a cancelled run was winding down: start
    /// again once it has.
    private var restartsWhenDone = false
    /// Photos the last run could not open (server photos, an unplugged
    /// drive, iCloud without network). They stay pending, so a later run
    /// tries them again — but `keepUp` does not start a run for them alone.
    private(set) var unreadableCount = 0

    var isScanning: Bool { task != nil }
    /// Nothing left to look at, and something was looked at.
    var isComplete: Bool { totalCount > 0 && scannedCount >= totalCount }

    init(
        pipeline: SubjectScanPipeline,
        store: MetadataStore,
        allowNetwork: @escaping @Sendable () -> Bool
    ) {
        self.pipeline = pipeline
        self.store = store
        self.allowNetwork = allowNetwork
    }

    /// Photos looked at so far, the run in flight included: what a progress
    /// line reads while the stored counts still describe the last run.
    var scannedSoFar: Int {
        guard let progress, progress.total > 0 else { return scannedCount }
        // `processed` counts photos that could not be opened too: cap at
        // what the last run could open, so the number does not drop at the end.
        return min(totalCount - unreadableCount, scannedCount + progress.processed)
    }

    /// The share of the library looked at, run in flight included; nil
    /// before anything is indexed.
    var coverageFraction: Double? {
        totalCount > 0 ? Double(scannedSoFar) / Double(totalCount) : nil
    }

    /// The Mac's Scan for People and Pets switch, on: start a run when
    /// something is left to look at, and nothing when the library is covered
    /// or a run is going. Called when the switch turns on, when the app opens
    /// and when Settings shows the row, so photos indexed since get looked at.
    /// `retryingUnreadable`: the switch itself turned on — try the photos the
    /// last run could not open too (a drive plugged back in, the network back).
    func keepUp(retryingUnreadable: Bool = false) {
        if retryingUnreadable { unreadableCount = 0 }
        if let task {
            if task.isCancelled { restartsWhenDone = true }
            return
        }
        refreshCoverage()
        guard totalCount - scannedCount > unreadableCount else { return }
        start()
    }

    /// "41,870 of 55,231 photos scanned" — the row's second line (FS-18.04
    /// §3, board `MAC_SettingsSources`).
    nonisolated static func statusLine(scanned: Int, total: Int, unreadable: Int = 0) -> String {
        guard total > 0 else {
            return String(localized: "No photos indexed yet", comment: "Mac Settings › Sources › Scan for People and Pets: empty library")
        }
        if scanned >= total {
            return String(localized: "Every photo scanned", comment: "Settings root, People and Pets value once the scan is complete")
        }
        if unreadable > 0, scanned + unreadable >= total {
            return String(localized: "\(scanned, format: .number) of \(total, format: .number) photos scanned · \(unreadable, format: .number) can’t be opened here",
                          comment: "Mac Settings › Sources › Scan for People and Pets: done, except photos on servers or unplugged drives")
        }
        return String(localized: "\(scanned, format: .number) of \(total, format: .number) photos scanned",
                      comment: "Mac Settings › Sources › Scan for People and Pets: photos looked at out of the library")
    }

    func refreshCoverage() {
        guard let coverage = try? store.subjectScanCoverage() else { return }
        scannedCount = coverage.scanned
        totalCount = coverage.total
    }

    func start() {
        guard task == nil else { return }
        // Set before the task runs so the row disables on the same frame as
        // the tap, the way the index controls do.
        progress = SubjectScanProgress(processed: 0, total: 0)
        let pipeline = pipeline
        let allowNetwork = allowNetwork()
        // Captures `self` weakly once, outside the task, rather than reading
        // the task's captured `self` from the pipeline's concurrency domain.
        // An update that lands after the run ended must not bring back a
        // bar: only a run still in flight takes one.
        let report: @Sendable (SubjectScanProgress) -> Void = { [weak self] update in
            Task { @MainActor in
                guard let self, self.task != nil else { return }
                self.progress = update
            }
        }
        task = Task { [weak self] in
            let summary = await pipeline.run(allowNetwork: allowNetwork, onProgress: report)
            await MainActor.run {
                guard let self else { return }
                self.task = nil
                self.progress = nil
                if !summary.wasCancelled, !summary.didNotStart { self.unreadableCount = summary.failed }
                self.refreshCoverage()
                if self.restartsWhenDone {
                    self.restartsWhenDone = false
                    self.keepUp()
                }
            }
        }
    }

    func cancel() {
        restartsWhenDone = false
        task?.cancel()
    }

    /// Throws away every result, so the next scan starts from nothing. What
    /// "turn this off" has to mean: the counts are derived data the user asked
    /// the app to compute, and they should be able to un-ask.
    func clear() {
        guard task == nil else { return }
        try? store.clearSubjectObservations()
        refreshCoverage()
    }
}
