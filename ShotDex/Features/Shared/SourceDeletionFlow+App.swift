import SwiftUI

/// The iOS app's `SourceDeletionContext`, read from the environment.
private struct AppSourceDeletion: ViewModifier {
    @Binding var request: DeletionTargetQueries.Request?
    var onCancelled: (() -> Void)? = nil
    let onFinished: (_ removed: Set<String>, DeletionService.Summary) -> Void
    @Environment(AppDependencies.self) private var dependencies

    func body(content: Content) -> some View {
        content.sourceDeletion($request, context: dependencies.sourceDeletion, onCancelled: onCancelled, onFinished: onFinished)
    }
}

extension AppDependencies {
    /// The deletion through the sources as this app runs it — the same for
    /// every screen, and for Duplicates' model (FS-19.04 §2).
    var sourceDeletion: SourceDeletionContext {
        let database = database
        let roots = folderRoots
        let banner = banner
        return SourceDeletionContext(
            makeService: { self.makeDeletionService() },
            makeQueries: { DeletionTargetQueries(database: database, hasTrash: { roots.hasTrash($0) }) },
            showBanner: { banner.show($0) }
        )
    }
}

extension View {
    /// Presents `request`'s confirmation and runs it through the sources.
    func sourceDeletion(_ request: Binding<DeletionTargetQueries.Request?>,
                        onCancelled: (() -> Void)? = nil,
                        onFinished: @escaping (_ removed: Set<String>, DeletionService.Summary) -> Void) -> some View {
        modifier(AppSourceDeletion(request: request, onCancelled: onCancelled, onFinished: onFinished))
    }
}
