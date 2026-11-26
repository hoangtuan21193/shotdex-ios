import CoreGraphics
import Foundation
import Photos
import Testing
import UIKit
@testable import ShotDexKit
@testable import ShotDex

/// FS-26 §4 Editor row and §7, AC-6: what the external screen shows of the
/// edit in progress, at what size, and when the editor's own frame serves.
struct ExternalEditProjectionTests {
    private let uhd = CGSize(width: 3840, height: 2160)

    private var exposed: PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments.exposure = 1
        return recipe
    }

    private var tightCrop: PhotoCropRecipe {
        var crop = PhotoCropRecipe.identity
        crop.rect = NormalizedRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
        return crop
    }

    /// AC-6 in order: Exposure +1.0 → the edit; Before/After held → the
    /// original; Crop opened (the frame being dragged) → the crop it had.
    @Test func ac6ExposureThenBeforeAfterThenCrop() {
        var state = ExternalEditorState(recipe: exposed)
        #expect(ExternalEditProjection.projectedRecipe(of: state) == exposed)
        #expect(ExternalEditProjection.kind(of: state) == .edit)

        state.showsOriginal = true
        let original = ExternalEditProjection.projectedRecipe(of: state)
        #expect(original.adjustments.exposure == 0)
        #expect(original.crop == .identity)
        #expect(ExternalEditProjection.kind(of: state) == .original)

        state.showsOriginal = false
        state.cropBeforeSession = tightCrop
        state.recipe.crop.rect = NormalizedRect(x: 0, y: 0, width: 0.9, height: 0.7)
        state.previewIsClean = false
        let cropping = ExternalEditProjection.projectedRecipe(of: state)
        #expect(cropping.crop == tightCrop, "the frame being dragged never reaches the screen")
        #expect(cropping.adjustments.exposure == 1)
    }

    /// The original keeps which file the edit is made on (RAW or JPEG).
    @Test func originalKeepsTheSourceFile() {
        var recipe = exposed
        recipe.source = .raw
        recipe.sourceFilename = "DSC04211.ARW"
        let state = ExternalEditorState(recipe: recipe, showsOriginal: true)
        let original = ExternalEditProjection.projectedRecipe(of: state)
        #expect(original.source == .raw)
        #expect(original.sourceFilename == "DSC04211.ARW")
        #expect(original.adjustments == PhotoEditRecipe.identity.adjustments)
    }

    /// AC-1's display: a 3:2 edit fits 3240×2160 on 4K; unknown aspect asks
    /// for the display's long edge; a portrait edit is 2160 tall.
    @Test func fullEdgeIsTheFittedLongEdge() {
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: 1.5) == 3240)
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: nil) == 3840)
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: 2.0 / 3.0) == 2160)
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: 0) == 3840)
    }

    /// Lower resolution while dragging: half, never below 640, never above
    /// the full frame.
    @Test(arguments: [(3240.0, 1620.0), (1000.0, 640.0), (500.0, 500.0)])
    func draftEdge(full: CGFloat, draft: CGFloat) {
        #expect(ExternalEditProjection.draftEdge(forFullEdge: full) == draft)
    }

    /// A finger on a slider → a draft; released → the full frame; a
    /// Before/After hold is never a draft.
    @Test func draftOnlyWhileAFingerMoves() {
        var state = ExternalEditorState(recipe: exposed, isAdjusting: true)
        let draft = ExternalEditProjection.request(for: state, displayPixels: uhd, aspect: 1.5)
        #expect(draft.isDraft && draft.maximumDimension == 1620)
        state.isAdjusting = false
        let full = ExternalEditProjection.request(for: state, displayPixels: uhd, aspect: 1.5)
        #expect(!full.isDraft && full.maximumDimension == 3240)
        state.isAdjusting = true
        state.showsOriginal = true
        let held = ExternalEditProjection.request(for: state, displayPixels: uhd, aspect: 1.5)
        #expect(!held.isDraft && held.kind == .original)
    }

    /// The editor's preview stands in for a draft whenever it is the plain
    /// edit, and for the full frame only with the display's pixels (a 1080p
    /// screen: yes at 2400; a 4K screen: no).
    @Test func editorFrameServesWhenItIsThePlainEdit() {
        let clean = ExternalEditorState(recipe: exposed, isAdjusting: true)
        let draft = ExternalEditProjection.request(for: clean, displayPixels: uhd, aspect: 1.5)
        #expect(ExternalEditProjection.editorFrameServes(draft, state: clean, editorFrameEdge: 900))

        let settled = ExternalEditorState(recipe: exposed)
        let fullUHD = ExternalEditProjection.request(for: settled, displayPixels: uhd, aspect: 1.5)
        #expect(!ExternalEditProjection.editorFrameServes(fullUHD, state: settled, editorFrameEdge: 2400))
        #expect(ExternalEditProjection.editorFrameServes(fullUHD, state: settled, editorFrameEdge: 3000),
                "≥ 90 % of 3240")
        let fullHD = ExternalEditProjection.request(for: settled, displayPixels: CGSize(width: 1920, height: 1080),
                                                    aspect: 1.5)
        #expect(ExternalEditProjection.editorFrameServes(fullHD, state: settled, editorFrameEdge: 2400))
        #expect(!ExternalEditProjection.editorFrameServes(fullHD, state: settled, editorFrameEdge: 0))
    }

    /// Never the stage's picture when it carries a tool: red mask overlay or
    /// a layer lifted out for dragging, Crop's uncropped framing, the
    /// original held.
    @Test func editorFrameNeverServesWithAToolOnIt() {
        let dirty = ExternalEditorState(recipe: exposed, isAdjusting: true, previewIsClean: false)
        let request = ExternalEditProjection.request(for: dirty, displayPixels: uhd, aspect: 1.5)
        #expect(!ExternalEditProjection.editorFrameServes(request, state: dirty, editorFrameEdge: 4000))

        let cropping = ExternalEditorState(recipe: exposed, cropBeforeSession: tightCrop)
        let cropRequest = ExternalEditProjection.request(for: cropping, displayPixels: uhd, aspect: 1.5)
        #expect(!ExternalEditProjection.editorFrameServes(cropRequest, state: cropping, editorFrameEdge: 4000))

        let held = ExternalEditorState(recipe: exposed, showsOriginal: true)
        let heldRequest = ExternalEditProjection.request(for: held, displayPixels: uhd, aspect: 1.5)
        #expect(!ExternalEditProjection.editorFrameServes(heldRequest, state: held, editorFrameEdge: 4000))
    }

    /// AC-20 (Editor): ⇧B blanks while a display shows ShotDex, and is bound
    /// to nothing without one, or while Hidden keeps the screen black.
    @Test(arguments: [(true, false, true), (false, false, false), (true, true, false), (false, true, false)])
    func blankKeyGate(projecting: Bool, isPrivate: Bool, blanks: Bool) {
        #expect(ExternalEditProjection.blankKeyIsActive(isProjecting: projecting,
                                                         isInPrivateContext: isPrivate) == blanks)
    }

    /// User 2026-11-27: in the editor B stays Compare always (FS-03.18 §6,
    /// FS-21.02 AC-72); the blank is ⇧B, which no editor key already takes —
    /// so plugging a display in never changes what a key does.
    @Test func blankKeyIsShiftBAndLeavesCompareOnB() {
        let shiftB = EditorShortcut.Key(input: .character("b"), modifiers: [.shift])
        #expect(ExternalEditProjection.blankKey == shiftB)
        #expect(EditorShortcut.compare.key == EditorShortcut.Key(input: .character("b")))
        for shortcut in EditorShortcut.allCases {
            #expect(shortcut.key != ExternalEditProjection.blankKey, "\(shortcut) already takes ⇧B")
        }
        #expect(VideoShortcut.label(ExternalEditProjection.blankKey) == "⇧B")
    }
}

/// Edges of the size and serving rules (round-1 test-coverage review).
struct ExternalEditProjectionEdgeTests {
    private let uhd = CGSize(width: 3840, height: 2160)

    @Test(arguments: [(1280.0, 640.0), (1281.0, 641.0), (640.0, 640.0), (639.0, 639.0), (0.0, 0.0)])
    func draftEdgeClamps(full: CGFloat, draft: CGFloat) {
        #expect(ExternalEditProjection.draftEdge(forFullEdge: full) == draft)
    }

    @Test(arguments: [(1.0 / 3.0, 1080.0), (21.0 / 9.0, 1920.0), (100.0, 1920.0), (0.01, 1080.0)])
    func fullEdgeExtremes(aspect: CGFloat, edge: CGFloat) {
        #expect(ExternalEditProjection.fullEdge(displayPixels: CGSize(width: 1920, height: 1080), aspect: aspect) == edge)
    }

    @Test func draftServedAtAnyEditorSize() {
        let state = ExternalEditorState(recipe: .identity, isAdjusting: true)
        let request = ExternalEditProjection.request(for: state, displayPixels: uhd, aspect: 1.5)
        #expect(ExternalEditProjection.editorFrameServes(request, state: state, editorFrameEdge: 4800))
    }

    @Test func fullEdgeIgnoresBadAspects() {
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: .infinity) == 3840)
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: -1) == 3840)
        #expect(ExternalEditProjection.fullEdge(displayPixels: uhd, aspect: .nan) == 3840)
        #expect(ExternalEditProjection.fullEdge(displayPixels: .zero, aspect: 1.5) == 0)
    }

    /// Before the first clean frame the aspect is unknown: the display's
    /// long edge, halved for a draft.
    @Test func nilAspectDraft() {
        let state = ExternalEditorState(recipe: .identity, isAdjusting: true)
        let request = ExternalEditProjection.request(for: state, displayPixels: uhd, aspect: nil)
        #expect(request.isDraft && request.maximumDimension == 1920)
    }

    /// Full 3240: served from 2916 (90 %) up to 4860 (150 %); a zoomed
    /// editor's 4800 serves, anything larger is rendered at size instead.
    @Test(arguments: [(2915.0, false), (2916.0, true), (4860.0, true), (4861.0, false)])
    func fullFrameServingWindow(edge: CGFloat, serves: Bool) {
        let state = ExternalEditorState(recipe: .identity)
        let request = ExternalEditProjection.request(for: state, displayPixels: uhd, aspect: 1.5)
        #expect(ExternalEditProjection.editorFrameServes(request, state: state, editorFrameEdge: edge) == serves)
    }

    @Test func showsOriginalWinsOverCrop() {
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments.exposure = 1
        var crop = PhotoCropRecipe.identity
        crop.rect = NormalizedRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
        let state = ExternalEditorState(recipe: recipe, cropBeforeSession: crop, showsOriginal: true)
        let projected = ExternalEditProjection.projectedRecipe(of: state)
        #expect(projected.crop == .identity && projected.adjustments.exposure == 0)
    }

    /// Every one of the four steps-aside makes the stage's picture unfit.
    @Test(arguments: 0..<16)
    func previewIsCleanOnlyWithNothingOnIt(bits: Int) {
        let clean = ExternalEditProjection.previewIsClean(
            isCropping: bits & 1 != 0, showsMaskOverlay: bits & 2 != 0,
            isEditingLayer: bits & 4 != 0, isEditingDrawing: bits & 8 != 0)
        #expect(clean == (bits == 0))
    }

    /// Closing the editor: only an edit thrown away leaves the screen.
    @Test(arguments: [(false, false, true), (true, false, false), (false, true, false), (true, true, false)])
    func revertOnClose(saved: Bool, fileCopy: Bool, reverts: Bool) {
        #expect(ExternalEditProjection.revertsToPhotoOnClose(isSaved: saved, isFileCopy: fileCopy) == reverts)
    }
}

/// FS-26 §7 Editor: at most 15 drafts a second.
struct ExternalEditPaceTests {
    @Test func firstDraftGoesAtOnce() {
        #expect(ExternalEditPace().delay(forFrameAt: 100) == 0)
    }

    @Test func backwardClockWaitsAtMostOneFrame() {
        var pace = ExternalEditPace(minimumInterval: 0.1)
        pace.recordFrame(at: 10)
        #expect(pace.delay(forFrameAt: 5) == 0.1)
        #expect(abs(pace.delay(forFrameAt: 10.05) - 0.05) < 1e-9)
    }

    @Test func exactBoundaryGoes() {
        var pace = ExternalEditPace()
        pace.recordFrame(at: 10)
        #expect(pace.delay(forFrameAt: 10 + 1.0 / 15) == 0)
    }

    @Test func nextDraftWaitsOutTheFrame() {
        var pace = ExternalEditPace()
        pace.recordFrame(at: 10)
        #expect(abs(pace.delay(forFrameAt: 10.02) - (1.0 / 15 - 0.02)) < 1e-9)
        #expect(pace.delay(forFrameAt: 10.1) == 0)
    }
}

/// FS-26 §4 Compare row, AC-7: board `IP_ExternalScreen` content `compare`.
struct ExternalCompareLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    /// The board: 3:2 photos 960×640 at y 220, labels at y 876, A left, B right.
    @Test func boardPair() {
        let a = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 6000, height: 4000), in: screen)
        let b = ExternalCompareLayout.pane(1, photoSize: CGSize(width: 6000, height: 4000), in: screen)
        #expect(a.photo == CGRect(x: 0, y: 220, width: 960, height: 640))
        #expect(b.photo == CGRect(x: 960, y: 220, width: 960, height: 640))
        #expect(a.labelTop == CGPoint(x: 480, y: 876))
        #expect(b.labelTop == CGPoint(x: 1440, y: 876))
    }

    /// A portrait photo would fill the height: it shrinks to keep its label
    /// on screen.
    @Test func portraitKeepsItsLabelOnScreen() {
        let pane = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 4000, height: 6000), in: screen)
        // Fitted into 960×980 (50pt kept above and below): 653.3×980 at y 50.
        #expect(abs(pane.photo.width - 980.0 * 2 / 3) < 0.01 && pane.photo.height == 980)
        #expect(pane.photo.minY == 50 && pane.photo.midX == 480)
        #expect(pane.labelTop.y == 1046)
    }

    /// The centred full-height fit is kept exactly while the label still
    /// fits under it ((1080 + 1012) / 2 + 16 + 18 = 1080), and given up one
    /// point later.
    @Test func labelRoomBoundary() {
        let fits = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 960, height: 1012), in: screen)
        #expect(fits.photo.height == 1012)
        let over = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 960, height: 1013), in: screen)
        #expect(over.photo.height == 980)
    }

    /// Any photo stays inside its own half, centred, with its label on
    /// screen; a degenerate size falls back to the 3:2 frame.
    @Test(arguments: [CGSize(width: 1000, height: 1), CGSize(width: 1, height: 1000), CGSize(width: 1, height: 1),
                      CGSize(width: -5, height: 10), CGSize(width: 0, height: 10), CGSize(width: 10, height: 0)])
    func anyPhotoStaysInItsHalf(size: CGSize) {
        for side in 0...1 {
            let pane = ExternalCompareLayout.pane(side, photoSize: size, in: screen)
            let column = CGRect(x: CGFloat(side) * 960, y: 0, width: 960, height: 1080)
            #expect(column.insetBy(dx: -0.01, dy: -0.01).contains(pane.photo), "\(size) side \(side)")
            #expect(pane.labelTop.x == column.midX)
            #expect(pane.labelTop.y + 18 <= 1080.01)
        }
        if size.width <= 0 || size.height <= 0 {
            #expect(ExternalCompareLayout.pane(0, photoSize: size, in: screen).photo
                    == CGRect(x: 0, y: 220, width: 960, height: 640))
        }
    }

    /// A screen of another height scales the band, gap and label with it:
    /// the DEBUG picture-in-picture (480×270) is the board at a quarter.
    @Test func scalesWithTheScreen() {
        let small = CGRect(x: 0, y: 0, width: 480, height: 270)
        let a = ExternalCompareLayout.pane(0, photoSize: CGSize(width: 3, height: 2), in: small)
        #expect(a.photo == CGRect(x: 0, y: 55, width: 240, height: 160))
        #expect(a.labelTop == CGPoint(x: 120, y: 219))
        let square = ExternalCompareLayout.pane(1, photoSize: CGSize(width: 1, height: 1), in: small)
        #expect(square.photo.width == 240 && square.labelTop.y + 4.5 <= 270)
        #expect(ExternalCompareLayout.scale(for: small) == 0.25)
    }

    @Test func zeroHeightScaleIsOne() {
        #expect(ExternalCompareLayout.scale(for: CGRect(x: 0, y: 0, width: 100, height: 0)) == 1)
    }

    /// The screen's own origin is honoured (a scene inset).
    @Test func offsetBounds() {
        let pane = ExternalCompareLayout.pane(1, photoSize: CGSize(width: 3, height: 2),
                                             in: CGRect(x: 100, y: 50, width: 1920, height: 1080))
        #expect(pane.photo == CGRect(x: 1060, y: 270, width: 960, height: 640))
    }

    /// Not loaded yet: a 3:2 frame, so the label is already where it lands.
    @Test func placeholderIsThreeByTwo() {
        let pane = ExternalCompareLayout.pane(1, photoSize: nil, in: screen)
        #expect(pane.photo == CGRect(x: 960, y: 220, width: 960, height: 640))
    }
}

/// The model's edit frame (FS-26 §4 Editor row, §6, AC-10).
@MainActor
struct ExternalDisplayEditFrameTests {
    private let display = ExternalDisplayModel.Display(bounds: CGSize(width: 1920, height: 1080),
                                                       pixelSize: CGSize(width: 3840, height: 2160))
    private let image = UIImage(cgImage: Self.pixel())

    fileprivate static func pixel() -> CGImage {
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    private func projecting() -> ExternalDisplayModel {
        let model = ExternalDisplayModel()
        model.displayConnected(display, session: "s")
        return model
    }

    @Test func frameTakenOnlyForTheEditOnScreen() {
        let model = projecting()
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame == nil, "nothing shown yet")
        model.show(.photo(assetId: "a", region: nil))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame == nil, "the Viewer's photo, not its edit")
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "b", kind: .edit, isFinal: true)
        #expect(model.editFrame == nil, "another photo's edit")
        model.showEditFrame(image, assetId: "a", kind: .original, isFinal: false)
        #expect(model.editFrame(for: "a")?.kind == .original)
    }

    @Test func noDisplayNoFrame() {
        let model = ExternalDisplayModel()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame == nil)
    }

    /// Q2: kept after the editor closes, until something else is shown.
    @Test func anotherItemLetsTheFrameGo() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.show(.edit(assetId: "a"))
        #expect(model.editFrame != nil, "the same edit again keeps it")
        model.show(.compare(a: "a", b: "b"))
        #expect(model.editFrame == nil)
    }

    /// Black at once, and nothing display-sized kept behind the black; the
    /// open editor hands a new frame over when Blank goes off.
    @Test func blankDropsTheFrame() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.toggleBlank()
        #expect(model.editFrame == nil && model.editFrame(for: "a") == nil)
        model.toggleBlank()
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame(for: "a") != nil, "B again: the edit is taken")
        model.isBlank = true
        #expect(model.editFrame == nil, "the setter (menu) too")
    }

    @Test func unplugDropsTheHeldEditToo() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        #expect(model.heldEdit != nil)
        model.displayDisconnected(session: "s")
        #expect(model.heldEdit == nil)
    }

    @Test func otherIdsLeaveFramesAlone() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.withdraw(["z"])
        #expect(model.editFrame(for: "a") != nil)
        model.show(.photo(assetId: "a", region: nil))
        model.releaseHeldEdit(assetId: "z")
        model.withdraw(["z"])
        #expect(model.heldEdit(for: "a") != nil)
        #expect(model.heldEdit(for: "b") == nil)
        #expect(model.editFrame(for: "b") == nil)
    }

    /// Reopened on a held photo: the held frame stays until the new edit
    /// frame exists; the second save replaces it; a discard drops both.
    @Test func reopenSaveAgainThenDiscard() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        model.show(.edit(assetId: "a"))
        #expect(model.heldEdit != nil)
        let second = UIImage(cgImage: Self.pixel())
        model.showEditFrame(second, assetId: "a", kind: .edit, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        #expect(model.heldEdit?.image === second)
        model.show(.edit(assetId: "a"))
        model.discardEdit(assetId: "a")
        #expect(model.heldEdit == nil && model.editFrame == nil)
    }

    /// The Viewer put the photo back before the editor said it discarded:
    /// the held edit still goes.
    @Test func discardAfterTheViewerReported() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        model.discardEdit(assetId: "a")
        #expect(model.heldEdit == nil)
        #expect(model.projection.lastShown == .photo(assetId: "a", region: nil))
    }

    @Test func finalReplacesDraft() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: false)
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame(for: "a")?.isFinal == true)
    }

    @Test func withdrawAndHiddenLetItGo() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.withdraw(["a"])
        #expect(model.editFrame == nil)

        model.show(.edit(assetId: "b"))
        model.showEditFrame(image, assetId: "b", kind: .edit, isFinal: true)
        let lease = model.privateContextLease()
        lease.begin()
        #expect(model.editFrame == nil)
        model.showEditFrame(image, assetId: "b", kind: .edit, isFinal: true)
        #expect(model.editFrame == nil, "never taken while Hidden is open")
        lease.end()
    }

    /// AC-10: unplugging drops the display-sized frame and nothing else —
    /// the edit stays what is shown, Blank stays — and the editor's three
    /// unsaved steps and their Undo are untouched.
    @Test func ac10UnplugKeepsTheEditAndUndo() {
        let model = projecting()
        let editor = PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
        for value in [0.3, 0.6, 1.0] { editor.setAdjustment(.exposure, value: value) }
        let before = editor.recipe
        let depth = editor.historyTimeline.count
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)

        model.displayDisconnected(session: "s")
        #expect(model.editFrame == nil)
        #expect(model.projection.lastShown == .edit(assetId: "a"))
        #expect(editor.recipe == before)
        #expect(editor.historyTimeline.count == depth)
        for _ in 0..<3 { editor.undo() }
        #expect(editor.recipe.adjustments.exposure == 0, "Undo still has all three steps")

        model.displayConnected(display, session: "s")
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame(for: "a") != nil, "re-plug: the editor's next frame is taken")
    }

    /// AC-11 with an edit up: Blank survives the unplug and the re-plug.
    @Test func blankSurvivesUnplugWithAnEdit() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.toggleBlank()
        model.displayDisconnected(session: "s")
        model.displayConnected(display, session: "s")
        #expect(model.isBlank)
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        #expect(model.editFrame(for: "a") == nil, "still black")
    }

    /// Saved, then the Viewer reports the same photo: the edit's last full
    /// frame is held until the photo decodes again; it goes with any other
    /// photo, a withdraw or Hidden.
    @Test func savedEditIsHeldOverItsPhoto() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        #expect(model.editFrame == nil)
        #expect(model.heldEdit(for: "a") != nil)
        model.showRegion(.photo(assetId: "a", region: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)))
        #expect(model.heldEdit(for: "a") != nil, "a zoom of the same photo keeps it")
        model.releaseHeldEdit(assetId: "a")
        #expect(model.heldEdit == nil)

        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        model.show(.photo(assetId: "b", region: nil))
        #expect(model.heldEdit == nil, "another photo")
    }

    /// Never held: a draft, the original, or an edit thrown away.
    @Test func onlyAFinalEditIsHeld() {
        let model = projecting()
        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: false)
        model.show(.photo(assetId: "a", region: nil))
        #expect(model.heldEdit == nil)

        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .original, isFinal: true)
        model.show(.photo(assetId: "a", region: nil))
        #expect(model.heldEdit == nil)

        model.show(.edit(assetId: "a"))
        model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
        model.discardEdit(assetId: "a")
        #expect(model.heldEdit == nil && model.editFrame == nil)
        #expect(model.projection.lastShown == .photo(assetId: "a", region: nil))
    }

    @Test func discardIgnoresAnotherItem() {
        let model = projecting()
        model.show(.compare(a: "a", b: "b"))
        model.discardEdit(assetId: "a")
        #expect(model.projection.lastShown == .compare(a: "a", b: "b"))
    }

    @Test func heldEditGoesWithWithdrawAndHidden() {
        let model = projecting()
        for withdraw in [true, false] {
            model.show(.edit(assetId: "a"))
            model.showEditFrame(image, assetId: "a", kind: .edit, isFinal: true)
            model.show(.photo(assetId: "a", region: nil))
            #expect(model.heldEdit != nil)
            if withdraw {
                model.withdraw(["a"])
            } else {
                let lease = model.privateContextLease()
                lease.begin()
                #expect(model.heldEdit == nil)
                lease.end()
            }
            #expect(model.heldEdit == nil)
        }
    }
}

/// The editor's side of AC-6: what the controller tells the external screen.
@MainActor
struct ExternalEditorStateTests {
    private func controller() -> PhotoEditorController {
        PhotoEditorController(asset: PHAsset(), sourceAlbum: nil, service: PhotoEditingService())
    }

    @Test func followsTheEditBeforeAfterAndAFinger() {
        let c = controller()
        c.setAdjustment(.exposure, value: 1)
        #expect(c.externalEditorState.recipe.adjustments.exposure == 1)
        #expect(c.externalEditorState.previewIsClean)
        c.showsOriginal = true
        #expect(c.externalEditorState.showsOriginal)
        c.showsOriginal = false
        c.beginContinuousChange()
        #expect(c.externalEditorState.isAdjusting)
        c.endContinuousChange()
        #expect(!c.externalEditorState.isAdjusting)
    }

    /// A drawing being made and a selected layer are drawn live on the
    /// stage, so its picture is not the edit; a layer drag counts as a
    /// finger on the photo; a cancelled brush stroke lets go.
    @Test func liveLayersAndGestures() {
        let c = controller()
        c.isEditingDrawing = true
        #expect(!c.externalEditorState.previewIsClean)
        c.isEditingDrawing = false
        c.selectedTool = .markup
        c.addTextOverlay()
        #expect(!c.externalEditorState.previewIsClean)
        c.beginOverlayGesture()
        #expect(c.externalEditorState.isAdjusting)
        c.endOverlayGesture()
        #expect(!c.externalEditorState.isAdjusting)
        c.beginContinuousChange()
        c.cancelBrushStroke()
        #expect(!c.externalEditorState.isAdjusting)
    }

    /// Crop open: the framing it opened on, while the draft moves; the
    /// stage's uncropped picture is not the edit.
    @Test func cropShowsTheFramingItOpenedOn() {
        let c = controller()
        let committed = c.recipe.crop
        c.selectedTool = .crop
        c.recipe.crop.rect = NormalizedRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let state = c.externalEditorState
        #expect(state.cropBeforeSession == committed)
        #expect(!state.previewIsClean)
        #expect(ExternalEditProjection.projectedRecipe(of: state).crop == committed)
        c.selectedTool = .adjust
        #expect(c.externalEditorState.cropBeforeSession == nil)
    }
}
