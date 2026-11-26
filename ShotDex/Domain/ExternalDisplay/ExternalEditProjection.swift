import CoreGraphics
import Foundation
import ShotDexKit

/// What the editor is doing, as far as the external screen cares (FS-26 §4
/// Editor row, AC-6). The editor reads this off its controller; the rules
/// below turn it into the frame the external screen shows.
struct ExternalEditorState: Equatable, Sendable {
    /// The edit in progress (the controller's recipe, crop draft included).
    var recipe: PhotoEditRecipe
    /// The framing Crop opened on — non-nil only while the Crop tool is up.
    /// The external screen keeps showing it: the client never sees the
    /// uncropped photo, the handles or a frame that is not chosen yet.
    var cropBeforeSession: PhotoCropRecipe?
    /// Before/After held (or the Show Original key): the original.
    var showsOriginal = false
    /// A finger is moving a slider or a handle: drafts, not the full frame.
    var isAdjusting = false
    /// The editor's own preview is the plain edit — no red mask overlay, no
    /// layer stepped aside for live dragging, not the uncropped Crop
    /// framing — so its frame can stand in for one rendered here.
    var previewIsClean = true
}

/// Which picture the external screen shows of the photo being edited.
enum ExternalEditFrameKind: Equatable, Sendable {
    /// The edit, without tool overlays.
    case edit
    /// The photo before the edit (Before/After held).
    case original
}

/// One frame to render for the external screen.
struct ExternalEditRequest: Equatable, Sendable {
    var kind: ExternalEditFrameKind
    /// The recipe to render: the edit with the committed crop, or the
    /// original. Never the uncropped Crop framing.
    var recipe: PhotoEditRecipe
    /// Long edge in pixels.
    var maximumDimension: CGFloat
    /// A lower-resolution frame while a finger moves (FS-26 §7 Editor row);
    /// the full frame follows on release.
    var isDraft: Bool
}

/// The rules of FS-26 §4 Editor row and §7 (Editor): what the external screen
/// shows while the editor is open, at what size, and when the editor's own
/// preview is good enough to send as it is.
enum ExternalEditProjection {
    /// The draft's share of the full frame's long edge while a finger moves.
    static let draftScale: CGFloat = 0.5
    /// Never below this, however small the display.
    static let minimumDraftEdge: CGFloat = 640
    /// An editor frame at least this share of the edge the display needs is
    /// sharp enough to send as the full frame (the same 90 % bar the Viewer's
    /// loader uses for "final").
    static let sharpEnough: CGFloat = 0.9
    /// A full frame from the editor larger than this share of what the
    /// display needs is not kept as the projection: the model would hold a
    /// zoomed editor's 4800px render for as long as the edit stays up.
    static let largestServed: CGFloat = 1.5

    /// The stage's picture is the plain edit: not Crop's uncropped framing,
    /// no red mask overlay, no layer or drawing lifted out of the bake to be
    /// drawn live (`PhotoEditorController.renderPreview`'s steps aside).
    static func previewIsClean(isCropping: Bool, showsMaskOverlay: Bool,
                               isEditingLayer: Bool, isEditingDrawing: Bool) -> Bool {
        !isCropping && !showsMaskOverlay && !isEditingLayer && !isEditingDrawing
    }

    static func kind(of state: ExternalEditorState) -> ExternalEditFrameKind {
        state.showsOriginal ? .original : .edit
    }

    /// The recipe the external screen renders: the original for
    /// Before/After; while Crop is open, the edit with the framing it had
    /// before Crop opened; otherwise the edit as it stands.
    static func projectedRecipe(of state: ExternalEditorState) -> PhotoEditRecipe {
        if state.showsOriginal {
            var original = PhotoEditRecipe.identity
            original.source = state.recipe.source
            original.sourceFilename = state.recipe.sourceFilename
            return original
        }
        var recipe = state.recipe
        if let committed = state.cropBeforeSession { recipe.crop = committed }
        return recipe
    }

    /// The long edge, in pixels, of the photo fitted to the display (FS-26
    /// §7: decoded at the display's size, no larger). `aspect` is width /
    /// height of the picture as framed, when known; unknown → the display's
    /// long edge, which is never too small.
    static func fullEdge(displayPixels: CGSize, aspect: CGFloat?) -> CGFloat {
        let longEdge = max(displayPixels.width, displayPixels.height)
        guard let aspect, aspect > 0, aspect.isFinite, displayPixels.width > 0, displayPixels.height > 0 else {
            return longEdge.rounded(.up)
        }
        let fitted = ExternalProjectionGeometry.fit(
            CGSize(width: aspect, height: 1),
            in: CGRect(origin: .zero, size: displayPixels)
        ).size
        return max(fitted.width, fitted.height).rounded(.up)
    }

    static func draftEdge(forFullEdge full: CGFloat) -> CGFloat {
        min(full, max(minimumDraftEdge, (full * draftScale).rounded()))
    }

    static func request(for state: ExternalEditorState, displayPixels: CGSize,
                        aspect: CGFloat?) -> ExternalEditRequest {
        let full = fullEdge(displayPixels: displayPixels, aspect: aspect)
        // Before/After is a hold: no finger is on a slider during it.
        let isDraft = state.isAdjusting && !state.showsOriginal
        return ExternalEditRequest(
            kind: kind(of: state),
            recipe: projectedRecipe(of: state),
            maximumDimension: isDraft ? draftEdge(forFullEdge: full) : full,
            isDraft: isDraft
        )
    }

    /// The editor's own preview frame stands in for `request` — no second
    /// render — when it shows the same picture: the edit, no tool overlay,
    /// Crop not open; and, for the full frame, when it has the pixels the
    /// display needs (and not far more, see `largestServed`). While a finger
    /// moves, its draft is the draft.
    static func editorFrameServes(_ request: ExternalEditRequest, state: ExternalEditorState,
                                  editorFrameEdge: CGFloat) -> Bool {
        guard request.kind == .edit, state.previewIsClean, state.cropBeforeSession == nil,
              editorFrameEdge > 0 else { return false }
        if request.isDraft { return true }
        return editorFrameEdge >= request.maximumDimension * sharpEnough
            && editorFrameEdge <= request.maximumDimension * largestServed
    }

    /// The editor closes: an edit thrown away — or saved as a copy, which
    /// leaves the photo itself as it was — leaves the screen (the photo as it
    /// is goes back up); an edit saved into the photo (`isSaved`), or a file
    /// copy's (it saves as it goes), stays up (Q2) — it is the photo now.
    static func revertsToPhotoOnClose(isSaved: Bool, isFileCopy: Bool) -> Bool {
        !isSaved && !isFileCopy
    }

    /// The editor's Blank Display key (FS-26 §5 Editor, AC-20; user
    /// 2026-11-27): **⇧B**. Bare `B` stays Compare whatever is plugged in
    /// (FS-03.18 §6, FS-21.02 AC-72), so the key next to it does the blank —
    /// one key, one meaning. The band gains no button for it.
    static let blankKey = EditorShortcut.Key(input: .character("b"), modifiers: [.shift])

    /// ⇧B answers only while a display shows ShotDex outside a private album
    /// (Hidden keeps the screen black anyway); otherwise it is bound to
    /// nothing and B is still Compare.
    static func blankKeyIsActive(isProjecting: Bool, isInPrivateContext: Bool) -> Bool {
        isProjecting && !isInPrivateContext
    }
}

/// The pace of frames rendered for the external screen (FS-26 §7: at least
/// 15 a second while a finger moves, and no more than that — every frame
/// rendered for the external screen is one the iPad's own preview waits
/// behind on the renderer).
struct ExternalEditPace: Equatable, Sendable {
    var minimumInterval: TimeInterval = 1.0 / 15
    private var lastFrame: TimeInterval?

    init(minimumInterval: TimeInterval = 1.0 / 15) {
        self.minimumInterval = minimumInterval
    }

    /// How long a frame asked for at `now` waits: at most one frame's time
    /// (67 ms), so the full frame on release still lands within AC-6's 150 ms.
    func delay(forFrameAt now: TimeInterval) -> TimeInterval {
        guard let lastFrame else { return 0 }
        // A clock that stepped back never holds a frame longer than one.
        return min(minimumInterval, max(0, lastFrame + minimumInterval - now))
    }

    mutating func recordFrame(at now: TimeInterval) {
        lastFrame = now
    }
}

/// Compare A/B on the external screen (FS-26 §4 Compare row, AC-7; board
/// `IP_ExternalScreen` content `compare`): each photo fitted to its half of
/// the screen, `A` / `B` 15pt under each, 16pt below the photo. A tall photo
/// is fitted above room for its label, so the label never leaves the screen.
/// The board is 1080pt tall; a screen of another height (a 720p TV, the
/// DEBUG picture-in-picture) scales the label, gap and band with it.
enum ExternalCompareLayout {
    /// Room kept above and below a photo's half for the label line.
    static let labelBand: CGFloat = 50
    /// Label top below the photo's bottom edge.
    static let labelGap: CGFloat = 16
    /// The label's line height, and its point size.
    static let labelHeight: CGFloat = 18
    static let labelSize: CGFloat = 15
    /// The board's screen height.
    static let boardHeight: CGFloat = 1080

    /// Board points to this screen's points.
    static func scale(for bounds: CGRect) -> CGFloat {
        bounds.height > 0 ? bounds.height / boardHeight : 1
    }

    struct Pane: Equatable {
        /// Where the photo is drawn.
        var photo: CGRect
        /// The label's top-centre point.
        var labelTop: CGPoint
    }

    /// The pane of `side` 0 (A, left) or 1 (B, right). `photoSize` nil (not
    /// loaded yet) → a 3:2 placeholder frame, so the label does not jump.
    static func pane(_ side: Int, photoSize: CGSize?, in bounds: CGRect) -> Pane {
        let half = bounds.width / 2
        let column = CGRect(x: bounds.minX + CGFloat(side) * half, y: bounds.minY, width: half, height: bounds.height)
        let scale = scale(for: bounds)
        let room = column.insetBy(dx: 0, dy: min(labelBand * scale, column.height / 4))
        let size = photoSize.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil } ?? CGSize(width: 3, height: 2)
        var photo = ExternalProjectionGeometry.fit(size, in: room)
        // Fitted to the half's full height when the band is not needed (the
        // board's 3:2 photo: 960×640 at y 220).
        let full = ExternalProjectionGeometry.fit(size, in: column)
        if full.maxY + (labelGap + labelHeight) * scale <= column.maxY { photo = full }
        return Pane(photo: photo, labelTop: CGPoint(x: column.midX, y: photo.maxY + labelGap * scale))
    }
}
