import Photos
import SwiftUI

/// What a deletion through the sources needs from the composition root, so
/// the iOS app and the Mac run the same flow (FS-19.04 §2).
struct SourceDeletionContext {
    let makeService: () -> DeletionService
    let makeQueries: () -> DeletionTargetQueries
    /// Shows the summary once the run is done; nil where there is no banner
    /// (the Mac: the confirmation already said where each photo goes).
    let showBanner: ((String) -> Void)?
}

/// The ShotDex confirmation and run of a deletion that reaches past Photos
/// (FS-19.04 §2): one alert naming where each photo goes, a second red one
/// for a volume with no Trash, then `DeletionService` — files to their
/// Trash, server copies hidden, the Photos part behind the system dialog.
/// Every screen that deletes a selection uses this one flow, so the words
/// and the order never differ between the grid, an album and the viewer.
struct SourceDeletionFlow: ViewModifier {
    @Binding var request: DeletionTargetQueries.Request?
    let context: SourceDeletionContext
    /// After the run: the ids no screen shows any more, and the summary.
    let onFinished: (_ removed: Set<String>, DeletionService.Summary) -> Void
    /// Cancel in either dialog, or a run that threw before it could report.
    var onCancelled: (() -> Void)? = nil

    @State private var permanent: DeletionTargetQueries.Request?
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .alert(
                request?.plan.title ?? "",
                // A request with `copies` waits on the platform's copy checklist instead.
                isPresented: Binding(get: { request.map { !$0.isConfirmed && $0.copies == nil } ?? false },
                                     set: { if !$0, request?.copies == nil { request = nil } }),
                presenting: request
            ) { pending in
                Button("Cancel", role: .cancel) {
                    request = nil
                    onCancelled?()
                }
                Button(pending.plan.confirmTitle, role: .destructive) {
                    request = nil
                    if pending.plan.needsPermanentConfirmation {
                        permanent = pending
                    } else {
                        run(pending)
                    }
                }
            } message: { pending in
                Text(pending.plan.message + "\n\n" + MixedDeletionPlan.footnote)
            }
            // Confirmed already (the copy checklist): only the no-Trash dialog may still ask.
            .onChange(of: request?.id) {
                guard let pending = request, pending.isConfirmed else { return }
                request = nil
                if pending.plan.needsPermanentConfirmation {
                    permanent = pending
                } else {
                    run(pending)
                }
            }
            .alert(
                permanent?.plan.permanentTitle ?? "",
                isPresented: Binding(get: { permanent != nil }, set: { if !$0 { permanent = nil } }),
                presenting: permanent
            ) { pending in
                Button("Cancel", role: .cancel) {
                    permanent = nil
                    onCancelled?()
                }
                Button(String(localized: "Delete Permanently", comment: "Deletion: second confirmation button for a volume with no Trash"), role: .destructive) {
                    permanent = nil
                    run(pending)
                }
            } message: { pending in
                Text(pending.plan.permanentMessage)
            }
            .alert(
                String(localized: "Couldn't Delete Photos", comment: "Deletion through sources: a file stayed"),
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                presenting: failure
            ) { _ in
                Button("OK", role: .cancel) { failure = nil }
            } message: { Text($0) }
    }

    private func run(_ pending: DeletionTargetQueries.Request) {
        let service = context.makeService()
        let queries = context.makeQueries()
        let showBanner = context.showBanner
        Task {
            do {
                let summary = try await service.run(pending.targets, alsoPhotos: pending.photosOnly)
                let ids = pending.photoIds
                let shown = try await Task.detached(priority: .userInitiated) { try queries.stillShown(photoIds: ids) }.value
                var removed = Set(pending.photoIds).subtracting(shown)
                // Photos items with no copy row: gone unless the dialog said Cancel.
                if summary.photosCancelled { removed.subtract(pending.photosOnly) }
                onFinished(removed, summary)
                if let reason = summary.failure {
                    let done = summary.banner(trashName: pending.plan.trashName)
                    failure = done.isEmpty ? reason : reason + "\n\n" + done
                } else {
                    let text = summary.banner(trashName: pending.plan.trashName)
                    if !text.isEmpty { showBanner?(text) }
                }
            } catch {
                failure = error.localizedDescription
                // The run stopped: the caller is no longer waiting on it.
                onCancelled?()
            }
        }
    }
}

extension View {
    /// Presents `request`'s confirmation and runs it through the sources.
    func sourceDeletion(_ request: Binding<DeletionTargetQueries.Request?>, context: SourceDeletionContext,
                        onCancelled: (() -> Void)? = nil,
                        onFinished: @escaping (_ removed: Set<String>, DeletionService.Summary) -> Void) -> some View {
        modifier(SourceDeletionFlow(request: request, context: context, onFinished: onFinished, onCancelled: onCancelled))
    }
}
