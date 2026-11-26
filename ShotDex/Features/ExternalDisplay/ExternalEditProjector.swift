import ShotDexKit
import SwiftUI

/// Puts the edit in progress on the external screen (FS-26 §4 Editor row,
/// AC-6; row 28g). The editor gains no button and no pill for it (§5, AC-20):
/// while a display shows ShotDex, the open editor reports `.edit` and hands
/// frames to `ExternalDisplayModel` as the photographer works.
///
/// Frames, cheapest first (FS-26 §7 Editor):
/// - the editor's own preview, when it is the plain edit — every draft
///   while a finger moves, and the full frame when it has the display's
///   pixels (a 1080p screen): no second render at all;
/// - otherwise a render of the projected recipe at the display's size
///   (`PhotoEditorController.renderExternalFrame`): the original for
///   Before/After, the committed crop while Crop is open, every layer baked,
///   no mask overlay — drafts at half size, the full frame on release; at
///   most 15 renders a second (the full frame waits ≤ 67 ms behind a draft). Latest wins: one render in flight, one
///   waiting, never a queue.
///
/// Holds no image itself: the model keeps the one display-sized frame.
@MainActor
final class ExternalEditProjector {
    private struct Job: Equatable {
        let request: ExternalEditRequest
        let assetId: String
    }

    private var pending: Job?
    private var inFlight: Job?
    /// The last full or draft frame this projector rendered and handed over.
    private var lastSent: Job?
    private var loop: Task<Void, Never>?
    /// Bumped on every stop: a render that lands after it is dropped.
    private var generation = 0
    private var pace = ExternalEditPace()
    /// Width / height of the edit as framed, from the editor's clean frames
    /// (the full frame's size follows it, FS-26 §7).
    private var aspect: CGFloat?

    /// The photo being edited, if the external screen may show it: library
    /// photos and file copies; a server-only photo never (as in the Viewer).
    static func projectableId(of origin: PhotoEditOrigin) -> String? {
        origin.isServerFile ? nil : origin.id
    }

    /// Something the external screen follows changed (the edit, a tool, a
    /// finger, the editor's preview, the display, Blank, Hidden).
    func update(controller: PhotoEditorController, model: ExternalDisplayModel) {
        guard let assetId = Self.projectableId(of: controller.origin),
              model.isProjecting, !model.isBlank, !model.projection.isInPrivateContext,
              let display = model.display
        else { return stop() }

        if model.projection.lastShown != .edit(assetId: assetId) {
            model.show(.edit(assetId: assetId))
        }
        // The model let the frame go (a re-plug, another item): start over.
        if model.editFrame(for: assetId) == nil { lastSent = nil }

        let state = controller.externalEditorState
        let editorFrame = controller.editedPreviewImage
        if let editorFrame, state.previewIsClean, !state.showsOriginal, editorFrame.size.height > 0 {
            aspect = editorFrame.size.width / editorFrame.size.height
        }
        // Before/After is the uncropped original: its own shape sizes it.
        let original = controller.originalPreviewImage
        let requestAspect = state.showsOriginal
            ? original.flatMap { $0.size.height > 0 ? $0.size.width / $0.size.height : nil }
            : aspect
        let request = ExternalEditProjection.request(for: state, displayPixels: display.pixelSize,
                                                     aspect: requestAspect)
        let editorEdge = editorFrame.map { max($0.size.width, $0.size.height) * $0.scale } ?? 0
        if let editorFrame,
           ExternalEditProjection.editorFrameServes(request, state: state, editorFrameEdge: editorEdge) {
            // The stage's own picture is the projection: nothing to render,
            // and anything rendering here is out of date.
            cancelRenders()
            model.showEditFrame(editorFrame, assetId: assetId, kind: .edit, isFinal: !request.isDraft)
            lastSent = nil
            return
        }

        let job = Job(request: request, assetId: assetId)
        guard job != lastSent, job != inFlight, job != pending else { return }
        // Before/After: the editor's own original goes up at once while the
        // display-sized one renders — a hold is short.
        if request.kind == .original, model.editFrame(for: assetId)?.kind != .original, let original {
            model.showEditFrame(original, assetId: assetId, kind: .original, isFinal: false)
        }
        pending = job
        if loop == nil {
            let generation = generation
            loop = Task { [weak self, controller, model] in
                await self?.run(controller: controller, model: model, generation: generation)
            }
        }
    }

    /// The editor closed, the display went, Blank or Hidden: nothing more is
    /// rendered. The frame already up stays the model's.
    func stop() {
        cancelRenders()
        lastSent = nil
    }

    private func cancelRenders() {
        generation += 1
        loop?.cancel()
        loop = nil
        pending = nil
        inFlight = nil
    }

    private func run(controller: PhotoEditorController, model: ExternalDisplayModel, generation: Int) async {
        while generation == self.generation, var job = pending {
            pending = nil
            // Every rendered frame is paced (a layer drag asks for full
            // frames): at most 15 a second behind the editor on the actor.
            let wait = pace.delay(forFrameAt: Self.now)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard generation == self.generation else { return }
            // Latest wins: a newer frame asked for while waiting replaces it.
            if let newer = pending { job = newer; pending = nil }
            inFlight = job
            let image = try? await controller.renderExternalFrame(job.request)
            guard generation == self.generation else { return }
            inFlight = nil
            pace.recordFrame(at: Self.now)
            if let image {
                model.showEditFrame(UIImage(cgImage: image), assetId: job.assetId,
                                    kind: job.request.kind, isFinal: !job.request.isDraft)
                lastSent = job
            } else {
                // Failed (the source not open yet, a decode error): asked
                // again at the next change, never left as "sent".
                lastSent = nil
            }
        }
        if generation == self.generation { loop = nil }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

/// What the projector watches, as one value: any change runs `update`.
private struct ExternalEditKey: Equatable {
    var state: ExternalEditorState
    /// By identity: a new preview is a new object (an `ObjectIdentifier`
    /// could be reused by the next allocation and miss a frame).
    var editorFrame: UIImage?
    var original: UIImage?
    var isProjecting: Bool
    var isBlank: Bool
    var isPrivate: Bool
    var pixels: CGSize?
    var lastShown: ExternalProjectionItem?
    var hasFrame: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.editorFrame === b.editorFrame && a.original === b.original
            && a.isProjecting == b.isProjecting && a.isBlank == b.isBlank && a.isPrivate == b.isPrivate
            && a.pixels == b.pixels && a.lastShown == b.lastShown && a.hasFrame == b.hasFrame
            && a.state == b.state
    }
}

private struct ExternalEditProjectionModifier: ViewModifier {
    let controller: PhotoEditorController
    @Environment(AppDependencies.self) private var dependencies
    @State private var projector = ExternalEditProjector()

    func body(content: Content) -> some View {
        let model = dependencies.externalDisplay
        content
            .onChange(of: key(model), initial: true) { _, _ in
                projector.update(controller: controller, model: model)
            }
            .onDisappear {
                projector.stop()
                leave(model)
            }
    }

    private func key(_ model: ExternalDisplayModel) -> ExternalEditKey {
        let id = ExternalEditProjector.projectableId(of: controller.origin)
        return ExternalEditKey(
            state: controller.externalEditorState,
            editorFrame: controller.editedPreviewImage,
            original: controller.originalPreviewImage,
            isProjecting: model.isProjecting,
            isBlank: model.isBlank,
            isPrivate: model.projection.isInPrivateContext,
            pixels: model.display?.pixelSize,
            lastShown: model.projection.lastShown,
            hasFrame: id.flatMap(model.editFrame(for:)) != nil
        )
    }

    /// Closed without saving: the screen goes back to the photo as it is —
    /// an edit thrown away is not left up for the room. Saved (or a file
    /// copy, which saves as it goes): the edit stays up (Q2) — it is the
    /// photo now.
    private func leave(_ model: ExternalDisplayModel) {
        guard let id = ExternalEditProjector.projectableId(of: controller.origin),
              // Saved as a copy, the photo under the Viewer is still the
              // original: its edit is not left up over it.
              ExternalEditProjection.revertsToPhotoOnClose(isSaved: controller.savedAssetID == id,
                                                           isFileCopy: controller.origin.fileCopy != nil)
        else { return }
        model.discardEdit(assetId: id)
    }
}

extension View {
    /// The editor's half of FS-26: the edit in progress on the external
    /// screen, with no control added to the editor.
    func projectsEditToExternalDisplay(_ controller: PhotoEditorController) -> some View {
        modifier(ExternalEditProjectionModifier(controller: controller))
    }
}
