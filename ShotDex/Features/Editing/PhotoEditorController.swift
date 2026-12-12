import CoreImage
import Photos
import SwiftUI
import UIKit
import ShotDexKit

enum PhotoEditorTool: String, CaseIterable, Identifiable {
    case adjust
    /// The old single Color tab, split into its three Lightroom blocks so each is
    /// one tap rather than a tap plus a section switch. The three sit together,
    /// right of Adjust, where Color used to be — the eighth tab is what pushed the
    /// bar to scroll horizontally (`PhotoEditorScreen.tabBar`).
    case colorMixer
    case pointColor
    case colorGrading
    case filters
    /// The Markup tab: text, image and signature-preset layers plus freehand
    /// drawing. The raw value stays `markup` for a clean identifier; the tab used
    /// to be "Text" before it grew image layers and a pencil.
    case markup
    case crop
    /// Heal and clone spots (FS-03.11 §2).
    case heal
    case masks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adjust: "Adjust"
        case .colorMixer: "Mixer"
        case .pointColor: "Point"
        case .colorGrading: "Grading"
        case .filters: "Filters"
        case .markup: "Markup"
        case .crop: "Crop"
        case .heal: "Heal"
        case .masks: "Masks"
        }
    }

    var systemImage: String {
        switch self {
        case .adjust: "slider.horizontal.3"
        case .colorMixer: "circle.hexagongrid"
        case .pointColor: "eyedropper"
        case .colorGrading: "paintpalette"
        case .filters: "camera.filters"
        case .markup: "pencil.tip.crop.circle"
        case .crop: "crop.rotate"
        case .heal: "bandage"
        case .masks: "circle.dashed"
        }
    }
}

/// The 28c bottom nav: one chip per editing group. Finer than `PhotoEditorTool` —
/// Light / Color / Effects / Detail / Optics / Geo all drive the single global
/// `.adjust` tool but show different rows — so the group is its own selection,
/// held on `EditorChromeModel.selectedGroup`. The chip order is the nav order.
enum EditorGroup: String, CaseIterable, Identifiable {
    case light
    case curve
    case color
    case colorMix
    case pointColor
    case grade
    case effects
    /// Right after Effects (FS-03.15e §1).
    case lensBlur
    case detail
    case optics
    case geo
    /// Last of the parameter groups, after Optics and RAW (FS-03.15a §3).
    case calibration
    /// Crop **and** geometry: the frame, and the six sliders that shape the same
    /// rectangle. Renamed from `crop` on 2026-09-22 when Geometry moved in with
    /// it; `EditorGroupMigration` converts the stored raw value.
    case cropGeometry = "cropGeometry"
    case heal
    case mask
    case markup
    case presets

    var id: String { rawValue }

    /// The chip's title on this photo: with Black & White on, Color Mix is
    /// the B&W Mix (FS-03.15a §2).
    func title(blackAndWhite: Bool) -> String {
        self == .colorMix && blackAndWhite ? "B&W Mix" : title
    }

    /// The wide sidebar's section name: the curve and the mixer get their
    /// full names there, where they are sections and not chips (board
    /// `IP1_Edit`). Black & White turns the mixer into the B&W one, and its
    /// header says so, as the phone chip does.
    func sidebarTitle(blackAndWhite: Bool = false) -> String {
        switch self {
        case .curve: "Tone Curve"
        case .colorMix: blackAndWhite ? "B&W Mix" : "Color Mixer"
        default: title
        }
    }

    /// Plain (not upper-cased) chip title, per 28c §5.
    var title: String {
        switch self {
        case .light: "Light"
        case .curve: "Curve"
        case .color: "Color"
        case .colorMix: "Color Mix"
        case .pointColor: "Point Color"
        case .grade: "Grading"
        case .effects: "Effects"
        case .lensBlur: "Lens Blur"
        case .detail: "Detail"
        case .optics: "Optics"
        case .geo: "Geometry"
        case .calibration: "Calibration"
        case .cropGeometry: "Crop"
        case .heal: "Heal"
        case .mask: "Mask"
        case .markup: "Markup"
        case .presets: "Presets"
        }
    }

    /// What the wide panel calls it. Only Crop differs: the sidebar's Crop stop
    /// carries the geometry sliders too, while the phone's wheel still has a
    /// separate Geo chip and would be lying if it said otherwise.
    var wideTitle: String {
        switch self {
        case .cropGeometry: "Crop & Geometry"
        default: title
        }
    }

    /// The wheel chip's glyph (Turn 31): each group is an icon over its label.
    var icon: String {
        switch self {
        case .light: "sun.max"
        case .curve: "chart.xyaxis.line"
        case .color: "drop.fill"
        case .colorMix: "circle.hexagongrid.fill"
        case .pointColor: "eyedropper"
        case .grade: "paintpalette"
        case .effects: "sparkles"
        case .lensBlur: "circle.dashed.inset.filled"
        case .detail: "wand.and.rays"
        case .optics: "camera.aperture"
        case .geo: "grid"
        case .calibration: "dial.medium"
        case .cropGeometry: "crop"
        case .heal: "bandage"
        case .mask: "circle.dashed"
        case .markup: "pencil.tip.crop.circle"
        case .presets: "camera.filters"
        }
    }

    /// The tool this group activates. The six adjustment-style groups share the
    /// global `.adjust` tool; the rest map one-to-one. (Optics and Geo have no
    /// parameters yet, so they sit on `.adjust` and show a placeholder.)
    var tool: PhotoEditorTool {
        switch self {
        case .light, .curve, .color, .colorMix, .effects, .lensBlur, .detail, .optics, .geo, .calibration: .adjust
        case .pointColor: .pointColor
        case .grade: .colorGrading
        case .cropGeometry: .crop
        case .heal: .heal
        case .mask: .masks
        case .markup: .markup
        case .presets: .filters
        }
    }
}

@MainActor
@Observable
final class PhotoEditorController {
    // Curve setters live in an extension at the end of this file.
    let origin: PhotoEditOrigin
    /// Nil for a server photo (FS-17.06 §5).
    var asset: PHAsset? { origin.asset }
    let sourceAlbum: PHAssetCollection?
    /// What `{camera}`-style tokens in a text layer expand to. Resolved once from
    /// the indexed row the caller already had — this is the whole reason the
    /// editor takes a `PhotoMetadata` at all.
    let overlayTokens: OverlayTokenValues

    private let service: PhotoEditingService
    private(set) var session: PhotoEditingSession?
    private(set) var loadedSource: LoadedPhotoEditSource?
    private(set) var selectedSourceOption: PhotoEditSourceOption?
    /// The file *Edit which version?* chose (FS-03.04b §3); nil opens the
    /// file the photo's saved edit was made on, or the RAW.
    var requestedSource: PhotoEditSource?
    /// This camera's RAW is one iOS can't read: the Source menu shows RAW
    /// dimmed, with the reason (AC-5).
    var isRAWSourceUnreadable = false

    var recipe = PhotoEditRecipe.identity
    private(set) var editedPreviewImage: UIImage?
    private(set) var originalPreviewImage: UIImage?
    private(set) var histogram = PhotoHistogram.empty
    private(set) var maskThumbnails: [UUID: UIImage] = [:]
    /// The photo through each film look, at swatch size. Filled one category at a
    /// time — fifty swatches means fifty lookup tables, and only one strip is ever
    /// on screen.
    private(set) var filterThumbnails: [PhotoFilter: UIImage] = [:]
    /// Swatches for the My LUTs row, keyed by LUT id. Cleared with the film
    /// swatches whenever what is under the look changes.
    private(set) var lutThumbnails: [String: UIImage] = [:]
    @ObservationIgnored private var lutThumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var colorSamplingImage: CGImage?
    @ObservationIgnored private var maskThumbnailSignature = ""
    @ObservationIgnored private var maskThumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var filterThumbnailSignature = ""
    @ObservationIgnored private var filterThumbnailTask: Task<Void, Never>?
    /// Which strip the Filters tab is showing. Session state, like the selected
    /// adjustment: it starts on the category the recipe's own look belongs to and is
    /// the user's business after that.
    private(set) var selectedFilterCategory: FilmLookCategory = .basic
    /// Crop is the one modal tool: entering it opens a draft session and leaving it
    /// any way other than `Done` throws the framing away, so every tool switch has
    /// to run through here rather than assigning the stored property.
    var selectedTool: PhotoEditorTool {
        get { currentTool }
        set {
            guard newValue != currentTool else { return }
            if currentTool == .crop { cancelCropSession() }
            // Visualize Spots is a Heal view: leaving Heal turns it off.
            if currentTool == .heal { isVisualizingSpots = false }
            currentTool = newValue
            if newValue == .crop { beginCropSession() }
        }
    }

    private var currentTool: PhotoEditorTool = .adjust
    var selectedAdjustment: PhotoAdjustmentKind = .exposure
    var selectedMaskID: UUID?
    var selectedComponentID: UUID?
    var selectedPointColorID: UUID?
    /// The red mask overlay (FS-03.13c §3), one rule at every layout: on while
    /// a finger works the shape, off `maskOverlayFadeDelay` after it lifts and
    /// at once when a slider moves — unless the Mask Overlay chip pins it, in
    /// which case it stays, sliders included.
    var showsMaskOverlay: Bool { isMaskOverlayPinned || isMaskOverlayAutomatic }
    /// The Mask Overlay chip.
    private(set) var isMaskOverlayPinned = false
    private(set) var isMaskOverlayAutomatic = false
    /// How long the automatic overlay stays after the finger lifts. A
    /// variable so a test does not wait the real 1.5s.
    @ObservationIgnored var maskOverlayFadeDelay: Duration = AppTheme.Motion.maskOverlayFadeDelay
    @ObservationIgnored private var maskOverlayFadeTask: Task<Void, Never>?
    /// A finger is on the shape: the overlay does not start its fade.
    @ObservationIgnored private var isShapingMask = false
    var showsOriginal = false
    /// Whether new mask regions and brush strokes add to or subtract from the
    /// selected mask. Lives here because the Add/Sub control in the action row and
    /// the brush both read it.
    var maskOperation: MaskBlendOperation = .add {
        didSet {
            brushIsEraser = maskOperation == .subtract
            guard maskOperation != oldValue else { return }
            revealMaskShape()
        }
    }
    private(set) var usesMaskAdjustmentScope = false

    /// A quarter of the image's short edge, like Lightroom's default: the first
    /// stroke should read as "I am painting a region", not a pen line.
    var brushSize = 0.25
    var brushFeather = 0.45
    var brushFlow = 0.8
    var brushIsEraser = false

    // Text/signature session state. Which layer is being worked on, and the look a
    // *new* layer inherits — tool-level, like the brush's size: a layer captures
    // them when it is created, and changing them afterwards is not an edit to the
    // photo.
    var selectedOverlayID: UUID?
    /// Whether the selected layer's *detail* panel is up. Separate from selection:
    /// a selected layer can be moved / resized / rotated on the photo while the list
    /// is still showing. Detail (fine sliders, content, font) is opened explicitly
    /// from a row's chevron.
    var showsOverlayDetail = false
    var lastFont = OverlayFontChoice.system
    var lastFill = OverlayColor.white

    private(set) var isLoading = true
    private(set) var isRendering = false
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    /// The photo would not open (FS-03.09 AC-15): kept apart from
    /// `errorMessage` because it says where to go next and closes the editor.
    private(set) var loadFailure: EditorLoadFailure?
    private(set) var didFallbackToJPEG = false
    private(set) var savedAssetID: String?

    @ObservationIgnored private var history = PhotoEditHistory()
    @ObservationIgnored private var cropSession: CropSession?
    /// Analysis-only context for Upright. Separate from the renderer's: it
    /// reads one 256px bitmap and never draws anything the user sees.
    @ObservationIgnored private static let uprightContext =
        CIContext(options: [.useSoftwareRenderer: false])

    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var interactiveRenderTask: Task<Void, Never>?
    @ObservationIgnored private var interactiveRenderPending = false
    @ObservationIgnored private var renderGeneration = 0
    @ObservationIgnored private var isContinuousChange = false
    /// A finger is on a slider, a handle or a layer (`isContinuousChange` or
    /// `isOverlayGesture`), observed: flips twice per gesture (never per
    /// frame), so the external screen sends drafts meanwhile and knows when
    /// the finger lifts and the full frame is due (FS-26 §7 Editor).
    private(set) var isAdjusting = false
    /// The crop and angle a turn of the photo started from (ruler, two
    /// fingers, Angle slider): each step fits the frame from there, so
    /// turning back in the same gesture gives the frame back (FS-03.17 §5).
    @ObservationIgnored private var straightenBase: (rect: NormalizedRect, degrees: Double)?
    /// A drag, pinch or slider sweep on an overlay layer is in progress. Its own
    /// flag rather than `isContinuousChange` because an overlay gesture must not
    /// drive the render loop at all — see `beginOverlayGesture`.
    @ObservationIgnored private var isOverlayGesture = false
    /// Pixels the photo is drawn at right now — the interactive render's target.
    /// Starts at the old flat ceiling and is replaced by the real stage size on
    /// first layout, so a controller nobody measured still renders something.
    @ObservationIgnored private var displayEdge: CGFloat = 1_024
    /// The size every frame of the gesture in progress renders at. Held so the
    /// resolution cannot change mid-drag.
    @ObservationIgnored private var frozenInteractiveEdge: CGFloat?
    /// Floor for a very small stage only. Nothing lowers the interactive render
    /// below the display size: a drag must never soften the photo.
    private static let minimumInteractiveEdge: CGFloat = 768
    /// The drag-time draft's share of the displayed edge (FS-03.18 §1).
    static let interactiveScale: CGFloat = 0.5
    /// Never below this, however small the stage.
    static let minimumDraftEdge: CGFloat = 640
    private static let rawDemosaicEdge: CGFloat = 768
    /// Nonisolated so it can be a default argument — the settle render's size is a
    /// constant, not actor state.
    nonisolated static let settleEdge: CGFloat = 2_400
    /// Ceiling for the settle render once the photo is pinched open. 2400 is about
    /// the pixels a whole photo needs on a phone at 100%; at 400% the same photo is
    /// being drawn four times that, so a flat 2400 made the picture soft exactly
    /// when the user zoomed in to look closely. Capped rather than uncapped:
    /// following an 800% zoom literally would ask Core Image for a 9600px frame.
    private static let zoomedSettleEdge: CGFloat = 4_800
    @ObservationIgnored private var activeBrushStrokeIndex: Int?
    @ObservationIgnored private var sessionBaselineRecipe = PhotoEditRecipe.identity
    /// Gradient components added this session that have never been placed. Only
    /// these take the drag-to-place gesture; once a gradient exists, a drag on
    /// the photo *moves* it (Snapseed-style) instead of silently rebuilding it
    /// from scratch. Session state on purpose — a component that came back from
    /// a saved recipe has a real shape, so it is by definition placed.
    @ObservationIgnored private var unplacedComponentIDs: Set<UUID> = []

    convenience init(
        asset: PHAsset,
        sourceAlbum: PHAssetCollection?,
        service: PhotoEditingService,
        metadata: PhotoMetadata? = nil,
        previewCache: EditorPreviewCache? = nil
    ) {
        self.init(origin: .asset(asset), sourceAlbum: sourceAlbum, service: service,
                  metadata: metadata, previewCache: previewCache)
    }

    init(
        origin: PhotoEditOrigin,
        sourceAlbum: PHAssetCollection?,
        service: PhotoEditingService,
        metadata: PhotoMetadata? = nil,
        previewCache: EditorPreviewCache? = nil
    ) {
        self.origin = origin
        self.sourceAlbum = sourceAlbum
        self.service = service
        self.previewCache = previewCache
        overlayTokens = OverlayTokenValues(metadata: metadata)
        let size = origin.pixelSize
        pixelSize = size
        panelAspect = EditorLayoutMetrics.panelAspect(
            pixelWidth: size.width, pixelHeight: size.height, crop: .identity
        )
    }

    /// The photo's shown size, read once — a server file's comes from its
    /// header, which is not free to read again every layout pass.
    @ObservationIgnored private let pixelSize: (width: Int, height: Int)

    /// The photo's shape for the phone panel's height (FS-03.13a §2): the
    /// asset's pixels and the crop the photo was saved with. Settled once when
    /// the saved recipe arrives, then fixed for the session — a crop made now
    /// does not change the panel; reopening the photo does.
    private(set) var panelAspect: Double?
    @ObservationIgnored private var hasSettledPanelAspect = false

    func settlePanelAspect(with saved: PhotoEditRecipe) {
        guard !hasSettledPanelAspect else { return }
        hasSettledPanelAspect = true
        if let aspect = EditorLayoutMetrics.panelAspect(
            pixelWidth: pixelSize.width, pixelHeight: pixelSize.height, crop: saved.crop
        ) {
            panelAspect = aspect
        }
    }

    /// Inside a tool, Undo stops where the tool opened (FS-03.13a §5): going
    /// further back is ✓ or ✕ first, so ✕ and Undo share one floor.
    var canUndo: Bool {
        guard history.canUndo else { return false }
        // Inside a tool Undo stops where the tool opened; the Curve tool opens
        // later than a Mask it sits in, so its floor is the higher one.
        let floor = max(stageEntry?.undoDepth ?? 0, curveEntry?.undoDepth ?? 0)
        return history.undoDepth > floor
    }
    var canRedo: Bool { history.canRedo }
    var recalledRecipe: PhotoEditRecipe? { session?.recalledRecipe }
    var canRecall: Bool { recalledRecipe != nil && recipe != recalledRecipe }
    var hasSessionChanges: Bool { recipe != sessionBaselineRecipe }
    var sourceOptions: [PhotoEditSourceOption] { session?.sourceOptions ?? [] }
    var isRAWSource: Bool { loadedSource?.info.isRAW == true }
    /// Whether this photo carries a depth map, which is what puts the Depth
    /// Blur row in Effects. Resolved once when the source loads: the check
    /// opens the file, so it must not run per panel rebuild.
    private(set) var hasDepthSource = false
    /// A RAW's As Shot white balance, read once when it opens — what the RAW
    /// White Balance slider reads its Kelvin around (FS-03.14b E7).
    private(set) var rawAsShotWhiteBalance: (kelvin: Double, tint: Double)?

    /// "5500 K" / "+10" for the RAW White Balance and Tint sliders when the
    /// As Shot pair is known; nil for any other slider.
    func rawWhiteBalanceText(_ kind: PhotoAdjustmentKind) -> String? {
        guard let asShot = rawAsShotWhiteBalance, kind == .rawTemperature || kind == .rawTint else { return nil }
        let neutral = RAWWhiteBalance.neutral(asShotKelvin: asShot.kelvin, asShotTint: asShot.tint, adjustments: currentAdjustments)
        if kind == .rawTemperature { return "\(Int((neutral.kelvin / 10).rounded()) * 10) K" }
        let tint = Int(neutral.tint.rounded())
        return tint > 0 ? "+\(tint)" : "\(tint)"
    }
    /// Whether the photo has a face, for the three face-part masks. Nil until
    /// the check has run on the first preview; once per photo, not per sheet.
    private(set) var hasFaces: Bool?
    /// Automatic-mask shapes (subject, sky, face parts) waiting on their first
    /// Vision pass. The phone panel shows a spinner on their thumbnail, a pill on
    /// the photo, and dims the rows until it ends (FS-03.05 §2).
    private(set) var detectingMaskComponentIDs: Set<UUID> = []
    /// Set for 3s when a detection came back empty: "Couldn't find a subject".
    private(set) var maskDetectionNotice: String?
    private var maskDetectionNoticeTask: Task<Void, Never>?

    /// True while the selected mask's shape is still being found.
    var isDetectingSelectedMask: Bool {
        guard let selectedMask else { return false }
        return selectedMask.components.contains { detectingMaskComponentIDs.contains($0.id) }
    }

    func isDetecting(mask: PhotoMask) -> Bool {
        mask.components.contains { detectingMaskComponentIDs.contains($0.id) }
    }
    var supportsHEICEditOutput: Bool {
        guard let session else { return false }
        return service.supportsEditOutputFormat(.heic, in: session)
    }

    var selectedMask: PhotoMask? {
        guard let selectedMaskID else { return nil }
        return recipe.masks.first { $0.id == selectedMaskID }
    }

    var selectedComponent: PhotoMaskComponent? {
        guard let selectedMask, let selectedComponentID else { return nil }
        return selectedMask.components.first { $0.id == selectedComponentID }
    }

    var editingMaskAdjustments: Bool {
        usesMaskAdjustmentScope && selectedMaskID != nil
    }

    var historyTimeline: [PhotoEditRecipe] { history.timeline(current: recipe) }
    var historyCurrentIndex: Int { history.currentIndex }

    var previewImage: UIImage? {
        if isVisualizingSpots, let map = spotMapImage { return map }
        if isVisualizingDepth, let map = depthMapImage { return map }
        return showsOriginal ? originalPreviewImage ?? editedPreviewImage : editedPreviewImage
    }

    // MARK: Lens Blur (FS-03.15e)

    /// Where this photo's depth comes from, for the group's header; `.none`
    /// until the group has been opened.
    private(set) var lensBlurDepthState: LensBlurDepth = .none
    /// The model is working the depth out; the group's controls wait.
    private(set) var isEstimatingDepth = false

    /// The header line under the Lens Blur title, or nil for a captured map.
    var lensBlurStatusText: String? {
        if isEstimatingDepth { return "Estimating depth…" }
        switch lensBlurDepthState {
        case .estimated: return "Estimated depth"
        case .failed: return Self.depthEstimationFailure
        case .none: return loadedSource == nil ? nil : "No depth for this photo"
        case .captured: return nil
        }
    }

    static let depthEstimationFailure = "Couldn't estimate depth for this photo."

    /// The controls work: there is depth, and it is not still being made.
    var isLensBlurAvailable: Bool {
        !isEstimatingDepth && (lensBlurDepthState == .captured || lensBlurDepthState == .estimated)
    }

    /// The group opened: work the depth out now, once, so the first drag
    /// does not wait on the model (FS-03.15e §3).
    func prepareLensBlurDepth() {
        guard let source = loadedSource?.info, !isEstimatingDepth else { return }
        isEstimatingDepth = true
        let renderer = service.renderer
        Task { @MainActor [weak self] in
            let state = (try? await renderer.prepareLensBlurDepth(for: source)) ?? .failed
            guard let self else { return }
            self.isEstimatingDepth = false
            self.lensBlurDepthState = state
            if self.isVisualizingDepth { self.refreshDepthMap() }
        }
    }

    /// One Lens Blur control; bracket a drag with begin/endContinuousChange.
    func updateLensBlur(_ change: (inout PhotoLensBlurRecipe) -> Void) {
        if !isContinuousChange { recordHistory() }
        change(&recipe.lensBlur)
        recipe.lensBlur.amount = min(1, max(0, recipe.lensBlur.amount))
        recipe.lensBlur.focusFar = min(1, max(0, recipe.lensBlur.focusFar))
        recipe.lensBlur.focusNear = min(1, max(0, recipe.lensBlur.focusNear))
        scheduleRender()
        if isVisualizingDepth { refreshDepthMap() }
    }

    /// A tap on the photo with Lens Blur open: the sharp band ±10 around the
    /// depth under the finger, one undo step (AC-55).
    func focusLensBlur(atDepth depth: Double) {
        recordHistory()
        recipe.lensBlur = recipe.lensBlur.focused(atDepth: depth)
        scheduleRender()
        if isVisualizingDepth { refreshDepthMap() }
    }

    func focusLensBlur(at point: NormalizedPoint) {
        guard let source = loadedSource?.info else { return }
        let renderer = service.renderer
        let crop = recipe.crop
        Task { @MainActor [weak self] in
            guard let depth = await renderer.lensBlurDepthValue(at: point, source: source, crop: crop) else { return }
            self?.focusLensBlur(atDepth: depth)
        }
    }

    func resetLensBlur() {
        guard recipe.lensBlur != .identity else { return }
        recordHistory()
        recipe.lensBlur = .identity
        scheduleRender()
    }

    /// Visualize Depth: the canvas shows the map with the sharp band lit.
    /// A view setting, never in the recipe.
    var isVisualizingDepth = false {
        didSet { refreshDepthMap() }
    }

    private(set) var depthMapImage: UIImage?

    private func refreshDepthMap() {
        guard isVisualizingDepth, let source = loadedSource?.info else {
            depthMapImage = nil
            return
        }
        let renderer = service.renderer
        let recipe = recipe
        let edge = max(editedPreviewImage?.size.width ?? 1200, editedPreviewImage?.size.height ?? 1200)
        Task { @MainActor [weak self] in
            let picture = await renderer.lensBlurDepthPicture(source: source, recipe: recipe, maximumDimension: edge)
            guard let self, self.isVisualizingDepth else { return }
            self.depthMapImage = picture.map { UIImage(cgImage: $0) }
        }
    }

    // MARK: Visualize Spots (FS-03.15c §3)

    /// On while Heal is open and the photographer asked for it; never in the
    /// recipe, so it cannot reach a save.
    var isVisualizingSpots = false {
        didSet { refreshSpotMap() }
    }

    /// 0…1, higher is more sensitive.
    var spotVisualizeThreshold = 0.5 {
        didSet { refreshSpotMap() }
    }

    private(set) var spotMapImage: UIImage?
    @ObservationIgnored private static let spotMapContext = CIContext(options: [.cacheIntermediates: false])

    private func refreshSpotMap() {
        guard isVisualizingSpots, let cgImage = editedPreviewImage?.cgImage else {
            spotMapImage = nil
            return
        }
        let map = SpotVisualizer.map(of: CIImage(cgImage: cgImage), threshold: spotVisualizeThreshold)
        spotMapImage = Self.spotMapContext.createCGImage(map, from: map.extent).map { UIImage(cgImage: $0) }
    }

    /// Shape of the previewed photo, held stable while only the render *size*
    /// changes. The stage lays out from this rather than from the bitmap, so a
    /// re-render at a different resolution cannot nudge the photo or the guides
    /// over it — a nudge that is a fraction of a point at 1× and eight times that
    /// at 800%, where it reads as the picture jumping.
    private(set) var previewAspectRatio: CGFloat = 1
    /// Everything about the recipe that changes the *shape* of the output. When
    /// this is unchanged, the aspect is reused verbatim.
    @ObservationIgnored private var previewAspectSignature = ""

    /// A fast, local, low-resolution frame of the photo, held only until the
    /// real preview lands.
    ///
    /// Opening the editor used to replace the photo the user was looking at with
    /// a centred spinner on black for as long as `beginSession` took — an iCloud
    /// round trip for anything not local. The picture is the thing the screen is
    /// for; it should not be the first thing to go.
    private(set) var placeholderImage: UIImage?
    /// The fast request came back empty because the original is in iCloud, so
    /// the wait is a download and the screen should say so.
    private(set) var isDownloadingFromCloud = false
    /// The original's download, 0…1, once PhotoKit (or the scripted iCloud)
    /// reports one: the stage card's percent and bar (FS-02.06 AC-3).
    private(set) var downloadFraction: Double?
    /// 15 s at 0%: iCloud is not answering (AC-5). The download goes on.
    private(set) var isDownloadStalled = false
    @ObservationIgnored private var loadingTask: Task<PhotoEditingSession, Error>?
    @ObservationIgnored private var stallTask: Task<Void, Never>?
    @ObservationIgnored private var zeroSince: ContinuousClock.Instant?

    // MARK: Multi-photo preview cache (FS-03.09b §2)

    /// The run's previews on disk; nil for a single-photo edit.
    @ObservationIgnored private let previewCache: EditorPreviewCache?
    /// The placeholder is this photo's full-quality preview, drawn with the
    /// recipe it is opening with — the picture it will show, so the stage
    /// shows it plainly instead of dimmed behind a spinner.
    private(set) var isPlaceholderFullQuality = false
    /// The placeholder came from the run's cache, so the low-resolution
    /// PhotoKit frame must not replace it when it arrives.
    @ObservationIgnored private var isPlaceholderCached = false
    @ObservationIgnored private var cachedEditedPreview: EditorCachedPreview?
    @ObservationIgnored private var cachedPreviewTask: Task<Void, Never>?
    /// The original preview was read back from the cache rather than drawn.
    @ObservationIgnored private var isOriginalFromCache = false
    /// The last settle render that drew exactly this recipe on a plain canvas
    /// — no crop frame, no mask tint, no layer lifted for editing. It is what
    /// the cache gets when the run moves to another photo.
    @ObservationIgnored private var lastCleanSettle: (image: UIImage, recipe: PhotoEditRecipe)?

    /// Whether the editor is doing work of its own right now. The run's
    /// preloader waits while it is, so the photo on screen always goes first.
    /// A photo still opening *behind its own cached preview* is not waited
    /// for: the picture is already up, and a quick walk down the filmstrip
    /// would otherwise keep the preloader parked for as long as it lasts.
    var isBusy: Bool {
        (isLoading && !isPlaceholderFullQuality)
            || isRendering || isSaving || isContinuousChange || isOverlayGesture
    }

    /// `draft` is the multi-photo run's parked edit for this photo, newer than
    /// what the photo was saved with. It goes on before the first render —
    /// applied afterwards, the saved recipe was drawn, shown, and then drawn
    /// over.
    func load(draft: PhotoEditRecipe? = nil) async {
        guard session == nil else { return }
        isLoading = true
        errorMessage = nil
        showCachedPreview(draft: draft)
        requestPlaceholder()
        startStallWatch()
        do {
            // Its own task, so Close cancels the download at once (AC-4)
            // however the load was started.
            let service = service, origin = origin
            let loading = Task { [weak self] in
                try await service.beginSession(for: origin, isOnCanvas: true) { value in
                    self?.reportDownload(value)
                }
            }
            loadingTask = loading
            let session = try await withTaskCancellationHandler {
                try await loading.value
            } onCancel: {
                loading.cancel()
            }
            loadingTask = nil
            stallTask?.cancel()
            downloadFraction = nil
            isDownloadStalled = false
            self.session = session
            let chosen = requestedSource.flatMap { source in
                session.sourceOptions.first { $0.source == source }
            }
            let option = chosen ?? session.preferredSource(for: session.recalledRecipe)
            guard let option else { throw PhotoEditingError.missingSource }
            try await selectSource(option, renders: false)

            // Photos gives ShotDex the immutable source plus our adjustment
            // data when `canHandleAdjustmentData` succeeds. Start from that
            // recipe so reopening an edited asset shows its latest crop and
            // adjustments instead of silently returning to the source image.
            // A pair's saved edit moves between its files by FS-03.04b AC-16:
            // onto the JPEG less the RAW-only settings, never onto the RAW.
            var initialRecipe = EditSourceChoice.startingRecipe(
                saved: session.recalledRecipe, opening: option.source
            ) ?? .identity
            initialRecipe.source = option.source
            initialRecipe.sourceFilename = option.filename
            recipe = initialRecipe
            sessionBaselineRecipe = initialRecipe
            settlePanelAspect(with: initialRecipe)
            history.clear()
            selectedMaskID = initialRecipe.masks.first?.id
            selectedComponentID = initialRecipe.masks.first?.components.first?.id
            selectedFilterCategory = initialRecipe.filter.category
            // One undoable step, like `apply(_:)`.
            if let draft, draft != recipe {
                recordHistory()
                recipe = resolvingUpright(draft)
            }
            let adoptedCache = await adoptCachedEditedPreview()
            if !adoptedCache {
                await renderNow()
            }
        } catch is CancellationError {
            // Closed while it opened: nothing to say.
        } catch {
            loadFailure = EditorLoadFailure.classify(
                error,
                accessIsLimited: PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
            )
        }
        loadingTask = nil
        stallTask?.cancel()
        stallTask = nil
        downloadFraction = nil
        isDownloadStalled = false
        cachedPreviewTask?.cancel()
        cachedPreviewTask = nil
        cachedEditedPreview = nil
        isLoading = false
        // The real preview is on screen; a second full-frame bitmap is not
        // something to keep for the rest of the session.
        placeholderImage = nil
        isPlaceholderFullQuality = false
        isPlaceholderCached = false
        isDownloadingFromCloud = false
    }

    /// Puts the run's cached preview of this photo on screen before anything
    /// else has happened: from memory in this frame when the photo was just
    /// left, from disk a moment later otherwise.
    private func showCachedPreview(draft: PhotoEditRecipe?) {
        guard let previewCache else { return }
        let id = origin.id
        let stamp = origin.stamp
        if let cached = previewCache.memoryEditedPreview(assetID: id, stamp: stamp, draft: draft) {
            adoptPlaceholder(cached)
            return
        }
        cachedPreviewTask = Task { [weak self] in
            guard let cached = await previewCache.editedPreview(assetID: id, stamp: stamp, draft: draft) else { return }
            self?.adoptPlaceholder(cached)
        }
    }

    private func adoptPlaceholder(_ cached: EditorCachedPreview) {
        guard isLoading else { return }
        placeholderImage = cached.image
        isPlaceholderCached = true
        isPlaceholderFullQuality = cached.isCurrent
        cachedEditedPreview = cached.isCurrent ? cached : nil
    }

    /// Uses the cached preview as the settled render when it was drawn from
    /// exactly this recipe, instead of drawing the same picture again. The
    /// histogram and the eyedropper read the clean picture, which is this one
    /// only when no layer sits on top — a photo with layers renders.
    private func adoptCachedEditedPreview() async -> Bool {
        await cachedPreviewTask?.value
        guard let cached = cachedEditedPreview,
              cached.fingerprint == EditorPreviewFingerprint.of(recipe),
              recipe.overlays.isEmpty,
              selectedTool != .crop,
              settleDimension <= Self.settleEdge,
              let cgImage = cached.image.cgImage
        else { return false }
        renderTask?.cancel()
        cancelInteractiveRender()
        renderGeneration += 1
        updatePreviewAspect(from: cached.image.size, recipe: renderReady(recipe))
        editedPreviewImage = cached.image
        colorSamplingImage = cgImage
        lastCleanSettle = (cached.image, recipe)
        await updateHistogram()
        refreshMaskThumbnails()
        refreshFilterThumbnails()
        isRendering = false
        return true
    }

    /// Hands this photo's previews to the run's cache as the canvas moves on,
    /// so coming back to it shows the picture at once. The edited preview
    /// only when the last clean settle drew the recipe as it stands now; the
    /// original only when it was drawn here rather than read from the cache.
    func storePreviewInCache() {
        // Left before it finished opening: the saved recipe is not known yet,
        // and a preview filed under the wrong one would be a wrong hit later.
        guard let previewCache, !isLoading, errorMessage == nil, loadFailure == nil,
              let option = selectedSourceOption
        else { return }
        var edited: (image: UIImage, recipe: PhotoEditRecipe)?
        if let settle = lastCleanSettle, settle.recipe == recipe {
            edited = (settle.image, recipe)
        }
        var original: (image: UIImage, optionID: String)?
        if let originalPreviewImage, !isOriginalFromCache {
            original = (originalPreviewImage, option.id)
        }
        // Untouched: the edited preview *is* the original, one file for both.
        var identity = PhotoEditRecipe.identity
        identity.source = recipe.source
        identity.sourceFilename = recipe.sourceFilename
        if let settle = edited, renderReady(recipe) == identity {
            original = (settle.image, option.id)
        }
        guard edited != nil || original != nil else { return }
        let id = origin.id
        let stamp = origin.stamp
        let baseline = sessionBaselineRecipe
        Task {
            await previewCache.store(
                assetID: id,
                stamp: stamp,
                baseline: baseline,
                edited: edited,
                original: original
            )
        }
    }

    /// Local only, fast format, no network: the point is to have *something* on
    /// screen this frame. If it comes back empty because the original lives in
    /// iCloud, that is itself worth saying.
    private func requestPlaceholder() {
        if let url = origin.localFileURL {
            // Already on this device: the file's own thumbnail.
            Task { [weak self] in
                let image = await Task.detached {
                    EmbeddedPreview.thumbnail(ofFileAt: url, maxPixelSize: 1024)?.image
                }.value
                guard let self, let image, self.isLoading, !self.isPlaceholderCached else { return }
                self.placeholderImage = UIImage(cgImage: image)
            }
            return
        }
        guard let asset else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 1024, height: 1024),
            contentMode: .aspectFit,
            options: options
        ) { [weak self] image, info in
            let isInCloud = (info?[PHImageResultIsInCloudKey] as? Bool) ?? false
            Task { @MainActor [weak self] in
                guard let self, self.isLoading, !self.isPlaceholderCached else { return }
                if let image {
                    self.placeholderImage = image
                } else if isInCloud {
                    self.isDownloadingFromCloud = true
                }
            }
        }
    }

    /// A tick of the original's download (AC-3). Any movement ends a stall.
    private func reportDownload(_ value: Double) {
        guard isLoading else { return }
        isDownloadingFromCloud = true
        downloadFraction = value
        if value > 0 {
            zeroSince = nil
            isDownloadStalled = false
        } else if zeroSince == nil {
            zeroSince = .now
        }
    }

    /// Watches the opening for 15 s at 0% — a download that never moves —
    /// and says so instead of spinning for ever (AC-5). Nothing is cancelled.
    private func startStallWatch() {
        stallTask?.cancel()
        zeroSince = .now
        stallTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.isLoading, !self.isPlaceholderFullQuality else { continue }
                let atZero = self.zeroSince.map { ContinuousClock.now - $0 } ?? .zero
                let stalled = EditorLoadFailure.isStalled(
                    atZeroFor: atZero,
                    fraction: self.downloadFraction,
                    isDownloading: self.isDownloadingFromCloud
                )
                if stalled != self.isDownloadStalled { self.isDownloadStalled = stalled }
            }
        }
    }

    func close() {
        // A download still running for this photo stops now (AC-4).
        loadingTask?.cancel()
        loadingTask = nil
        stallTask?.cancel()
        cachedPreviewTask?.cancel()
        renderTask?.cancel()
        interactiveRenderTask?.cancel()
        maskThumbnailTask?.cancel()
        filterThumbnailTask?.cancel()
        lutThumbnailTask?.cancel()
        if let session {
            service.endSession(session)
        }
        // The decoded original kept for settle renders (FS-03.18 AC-5) goes
        // with the editor — only this editor's, in case the next is open.
        // Every file this editor asked to keep, not just the one loaded
        // now: Source can have switched files since, and the renderer may
        // still hold an earlier one (a RAW is never kept). Queued on the
        // renderer behind any render already sent, so a render cannot keep
        // it again after this.
        let urls = keptOriginalURLs
        if !urls.isEmpty {
            let renderer = service.renderer
            Task {
                for url in urls { await renderer.releaseDecodedOriginal(of: url) }
            }
        }
    }

    func selectSource(
        _ option: PhotoEditSourceOption,
        renders: Bool = true
    ) async throws {
        guard let session else { throw PhotoEditingError.unavailable }
        isLoading = true
        defer { isLoading = false }
        let loaded = try await service.loadSource(option, in: session)
        selectedSourceOption = option
        loadedSource = loaded
        // Off the main actor: this opens the file to look at its auxiliary
        // data, and a Portrait original is a large HEIC.
        let url = loaded.info.url
        hasDepthSource = await Task.detached(priority: .userInitiated) {
            DepthImageReader.hasDepth(at: url)
        }.value
        let isRAW = loaded.info.isRAW
        rawAsShotWhiteBalance = isRAW
            ? await Task.detached(priority: .userInitiated) { PhotoRenderService.asShotWhiteBalance(at: url) }.value
            : nil
        recipe.source = option.source
        recipe.sourceFilename = option.filename
        await renderOriginal()
        if renders { await renderNow() }
        await detectFaces()
        await resolveLensProfile(for: loaded.info)
    }

    /// Runs the face check once, on the unedited preview `renderOriginal` just
    /// made — the edited one does not exist yet on first load. Off the main
    /// actor: Vision on a preview is tens of milliseconds, not nothing.
    private func detectFaces() async {
        guard hasFaces == nil, let cgImage = originalPreviewImage?.cgImage else { return }
        let count = await Task.detached(priority: .utility) {
            PhotoRenderService.faceCount(in: cgImage)
        }.value
        // Nil = Vision could not run; leave the rows live rather than claim
        // there is no face.
        hasFaces = count.map { $0 > 0 }
    }

    func recallLastEdit() {
        guard let recalledRecipe else { return }
        recordHistory()
        recipe = recalledRecipe
        if let session,
           let option = session.preferredSource(for: recalledRecipe),
           option.id != selectedSourceOption?.id {
            Task {
                do {
                    try await selectSource(option, renders: false)
                    scheduleRender()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } else {
            scheduleRender()
        }
    }

    func reset() {
        recordHistory()
        let source = recipe.source
        let filename = recipe.sourceFilename
        let sourceAssetIdentifier = recipe.sourceAssetIdentifier
        recipe = .identity
        recipe.source = source
        recipe.sourceFilename = filename
        recipe.sourceAssetIdentifier = sourceAssetIdentifier
        selectedMaskID = nil
        selectedComponentID = nil
        selectedOverlayID = nil
        showsOverlayDetail = false
        isEditingText = false
        scheduleRender()
    }

    func undo() {
        guard canUndo, let previous = history.undo(current: recipe) else { return }
        recipe = previous
        uprightGuideNotice = nil
        repairSelection()
        scheduleRender()
    }

    func redo() {
        guard let next = history.redo(current: recipe) else { return }
        recipe = next
        uprightGuideNotice = nil
        repairSelection()
        scheduleRender()
    }

    func beginContinuousChange() {
        guard !isContinuousChange else { return }
        history.record(recipe)
        isContinuousChange = true
        isAdjusting = true
        straightenBase = nil
        scheduleInteractiveRender()
    }

    func endContinuousChange() {
        guard isContinuousChange else { return }
        isContinuousChange = false
        isAdjusting = false
        straightenBase = nil
        // Next gesture re-picks its resolution from what this one measured.
        frozenInteractiveEdge = nil
        interactiveRenderPending = true
        if interactiveRenderTask == nil {
            scheduleRender(delay: .zero)
        }
    }

    var currentAdjustments: PhotoAdjustments {
        if let index = selectedMaskIndex, editingMaskAdjustments {
            return recipe.masks[index].adjustments
        }
        return recipe.adjustments
    }

    func adjustmentValue(_ kind: PhotoAdjustmentKind) -> Double {
        // An absolute white balance (an imported look, E7) reads where it
        // sits against As Shot.
        if let asShot = rawAsShotWhiteBalance {
            if kind == .rawTemperature, let kelvin = currentAdjustments.rawWhiteBalanceKelvin {
                return min(1, max(-1, (kelvin - asShot.kelvin) / RAWWhiteBalance.kelvinPerUnit))
            }
            if kind == .rawTint, let tint = currentAdjustments.rawWhiteBalanceTint {
                return min(1, max(-1, (tint - asShot.tint) / RAWWhiteBalance.tintPerUnit))
            }
        }
        return currentAdjustments[kind]
    }

    func setAdjustment(_ kind: PhotoAdjustmentKind, value: Double) {
        if !isContinuousChange { recordHistory() }
        writeAdjustment(kind, value: value)
        scheduleRender()
    }

    // MARK: People (FS-03.15d §3)

    /// How many people Vision separates in the photo, at most four; nil until
    /// counted. Zero on the simulator, where Vision cannot do it.
    private(set) var peopleCount: Int?

    /// Semantic-matte parts this photo's file can make.
    var availableSemanticParts: Set<PhotoPersonPart> {
        loadedSource.map { PhotoRenderService.availableSemanticParts(at: $0.info.url) } ?? []
    }

    /// Counts the people once, on the unedited preview, for the People list.
    func countPeopleIfNeeded() {
        guard peopleCount == nil, let cgImage = originalPreviewImage?.cgImage else { return }
        peopleCount = PhotoRenderService.personCount(in: cgImage)
    }

    /// The People list's person rows: All People, then Person 1…n.
    static func peopleRows(count: Int) -> [(title: String, person: Int?)] {
        [("All People", nil)] + (0..<min(4, max(0, count))).map { ("Person \($0 + 1)", $0 + 1) }
    }

    /// A People mask for `person` (nil = everyone) and `part`. Refused, with
    /// the reason, when the part needs a semantic matte this photo lacks —
    /// nothing is made, as for any kind that cannot work (FS-03.05 §2).
    @discardableResult
    func addPeopleMask(person: Int?, part: PhotoPersonPart) -> String? {
        addPeopleMask(person: person, part: part, available: availableSemanticParts)
    }

    @discardableResult
    func addPeopleMask(person: Int?, part: PhotoPersonPart, available: Set<PhotoPersonPart>) -> String? {
        if part.needsSemanticMatte, !available.contains(part) {
            return "Needs a Portrait photo taken on iPhone"
        }
        addMask(kind: .people)
        guard let maskIndex = recipe.masks.indices.last,
              let componentIndex = recipe.masks[maskIndex].components.indices.last
        else { return nil }
        recipe.masks[maskIndex].components[componentIndex].personIndex = person
        recipe.masks[maskIndex].components[componentIndex].personPart = part == .entire ? nil : part
        scheduleRender()
        return nil
    }

    /// Set by a mask's Edit Curve: the curve editor then edits that mask's
    /// curve. Cleared when the editor is left.
    var curveTargetMaskID: UUID?

    /// The picked mask's Color swatch; nil when no mask is being adjusted.
    var selectedMaskTint: PhotoMaskTint? {
        guard let index = selectedMaskIndex, editingMaskAdjustments else { return nil }
        return recipe.masks[index].tint
    }

    /// Sets the picked mask's Color. Bracket a wheel drag with
    /// begin/endContinuousChange so it is one undo step.
    func setSelectedMaskTint(_ tint: PhotoMaskTint?) {
        guard let index = selectedMaskIndex, editingMaskAdjustments else { return }
        if !isContinuousChange { recordHistory() }
        recipe.masks[index].tint = (tint?.isIdentity ?? true) ? nil : tint
        hideMaskShapeForAdjustment()
        scheduleRender()
    }

    private func writeAdjustment(_ kind: PhotoAdjustmentKind, value: Double) {
        if let index = selectedMaskIndex, editingMaskAdjustments {
            recipe.masks[index].adjustments[kind] = value
            hideMaskShapeForAdjustment()
        } else {
            recipe.adjustments[kind] = value
            // Dragging a white balance an imported look set absolutely keeps it
            // absolute: the slider writes the Kelvin it now shows (E7).
            if let asShot = rawAsShotWhiteBalance {
                if kind == .rawTemperature, recipe.adjustments.rawWhiteBalanceKelvin != nil {
                    recipe.adjustments.rawWhiteBalanceKelvin = asShot.kelvin + value * RAWWhiteBalance.kelvinPerUnit
                }
                if kind == .rawTint, recipe.adjustments.rawWhiteBalanceTint != nil {
                    recipe.adjustments.rawWhiteBalanceTint = asShot.tint + value * RAWWhiteBalance.tintPerUnit
                }
            }
        }
    }

    func chooseFilter(_ filter: PhotoFilter) {
        guard recipe.filter != filter || recipe.lutID != nil else { return }
        recordHistory()
        recipe.filter = filter
        // A film look and a LUT are one choice of look, not two layers.
        recipe.lutID = nil
        scheduleRender()
    }

    /// An imported LUT as the look. Replaces the film look rather than
    /// stacking on it: two looks at once is a grade nobody asked for.
    func chooseLUT(_ id: String) {
        guard recipe.lutID != id else { return }
        recordHistory()
        recipe.filter = .original
        recipe.lutID = id
        scheduleRender()
    }

    /// Edge of the long-press preview: big enough to judge a look on a
    /// phone-width card, small enough to render before the menu finishes
    /// opening.
    static let lookPreviewEdge: CGFloat = 720

    /// This photo with a look on it, for the tile's long-press menu
    /// (FS-03.18 §2): Lightroom previews a preset before it applies, and the
    /// menu is where ShotDex's long press already goes. Touches neither the
    /// recipe nor History.
    func lookPreview(_ change: (inout PhotoEditRecipe) -> Void) async -> UIImage? {
        guard let loadedSource else { return nil }
        var candidate = recipe
        change(&candidate)
        guard let image = try? await service.renderer.renderPreview(
            source: loadedSource.info,
            recipe: candidate,
            maximumDimension: Self.lookPreviewEdge
        ) else { return nil }
        return UIImage(cgImage: image)
    }

    func chooseFilterCategory(_ category: FilmLookCategory) {
        guard selectedFilterCategory != category else { return }
        selectedFilterCategory = category
        refreshFilterThumbnails()
    }

    func editGlobalAdjustments() {
        usesMaskAdjustmentScope = false
        selectedTool = .adjust
        scheduleRender()
    }

    /// Enters the single-mask editor: the panel keeps showing the Masks tab, but
    /// every slider now writes into that mask.
    func editSelectedMaskAdjustments() {
        guard selectedMaskID != nil else { return }
        usesMaskAdjustmentScope = true
        selectedTool = .masks
        selectedAdjustment = .exposure
        revealMaskShape()
        // The overlay only draws inside this editor, so entering it changes the
        // render even when `revealMaskShape` found the flag already on and
        // scheduled nothing.
        scheduleRender(delay: .zero)
    }

    /// The Mask Overlay chip (and the sidebar's menu item of the same name):
    /// pins the overlay on, or hands it back to the automatic rule.
    func setMaskOverlay(_ shows: Bool) {
        isMaskOverlayPinned = shows
        scheduleRender(delay: .zero)
    }

    /// The user is working on the mask's *shape* — creating or opening a
    /// mask, a tap on it, inverting, changing a shape: the overlay shows it,
    /// and fades after `maskOverlayFadeDelay` unless a finger is still down.
    func revealMaskShape() {
        let wasShowing = showsMaskOverlay
        isMaskOverlayAutomatic = true
        if isShapingMask {
            maskOverlayFadeTask?.cancel()
        } else {
            scheduleMaskOverlayFade()
        }
        if !wasShowing { scheduleRender(delay: .zero) }
    }

    /// A finger went down on the shape — a stroke, a gradient drag.
    func beginMaskShaping() {
        isShapingMask = true
        revealMaskShape()
    }

    /// …and lifted: the overlay starts its fade.
    func endMaskShaping() {
        isShapingMask = false
        scheduleMaskOverlayFade()
    }

    private func scheduleMaskOverlayFade() {
        maskOverlayFadeTask?.cancel()
        let delay = maskOverlayFadeDelay
        maskOverlayFadeTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.isMaskOverlayAutomatic else { return }
            self.isMaskOverlayAutomatic = false
            if !self.isMaskOverlayPinned { self.scheduleRender(delay: .zero) }
        }
    }

    /// The moment the user starts dialling the mask's effect the automatic
    /// overlay gets out of the way of what the adjustment looks like. A pinned
    /// one stays: the user asked for it.
    private func hideMaskShapeForAdjustment() {
        maskOverlayFadeTask?.cancel()
        guard isMaskOverlayAutomatic else { return }
        isMaskOverlayAutomatic = false
    }

    /// Leaves the single-mask editor and returns to the mask list.
    func closeSelectedMaskAdjustments() {
        usesMaskAdjustmentScope = false
        scheduleRender()
    }

    func setFilterIntensity(_ value: Double) {
        if !isContinuousChange { recordHistory() }
        recipe.filterIntensity = min(1, max(0, value))
        scheduleRender()
    }

    /// `Reset` in a group header: clears just that group's sliders.
    func resetAdjustments(_ kinds: [PhotoAdjustmentKind]) {
        recordHistory()
        let defaults = PhotoAdjustments()
        for kind in kinds {
            writeAdjustment(kind, value: defaults[kind])
        }
        scheduleRender()
    }

    /// Auto has a photo to read and writes the photo's own sliders — never a
    /// mask's, which `writeAdjustment` would otherwise target.
    var canApplyAutoLight: Bool {
        originalPreviewImage != nil && !editingMaskAdjustments
    }

    /// Light's Auto: sets the five tone sliders from the unedited photo's
    /// luminance (`AutoLight`). One history step; false when there is no
    /// preview to read yet, so the sliders are left alone rather than zeroed.
    @discardableResult
    func applyAutoLight() -> Bool {
        guard canApplyAutoLight,
              let cgImage = originalPreviewImage?.cgImage,
              let luminance = Self.luminanceHistogram(of: cgImage),
              luminance.reduce(0, +) > 0
        else { return false }
        recordHistory()
        for (kind, value) in AutoLight.adjustments(luminance: luminance) {
            writeAdjustment(kind, value: value)
        }
        scheduleRender()
        return true
    }

    /// 256-bin luminance of a downsampled copy (longest edge 256): enough for
    /// percentiles, cheap enough for a tap on the main actor.
    static func luminanceHistogram(of image: CGImage) -> [Double]? {
        let longest = max(image.width, image.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 256 / Double(longest))
        let width = max(1, Int(Double(image.width) * scale))
        let height = max(1, Int(Double(image.height) * scale))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var bins = [Double](repeating: 0, count: 256)
        for value in pixels { bins[Int(value)] += 1 }
        return bins
    }

    func resetAdjustment(_ kind: PhotoAdjustmentKind) {
        recordHistory()
        writeAdjustment(kind, value: PhotoAdjustments()[kind])
        scheduleRender()
    }

    /// Whether PhotoKit will let this asset be put back to the camera's frame.
    /// False for an asset that was never edited, and for one the app may not
    /// write to (a shared album's photo, say).
    var canRevertToOriginal: Bool {
        asset?.canPerform(.content) ?? false
    }

    /// Throws away every saved edit on the asset — including ones made in
    /// Photos — and closes the editor, since what it is editing no longer
    /// exists. Distinct from `reset()`, which only undoes this session.
    func revertToOriginal(completion: @escaping () -> Void) {
        guard let asset else { return completion() }
        Task { @MainActor in
            try? await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).revertAssetContentToOriginal()
            }
            completion()
        }
    }

    /// Lightroom's Upright: find the frame's own lines and set the geo
    /// controls that put them back where the eye expects them.
    ///
    /// Reads the **original** render, not the edited one — analysing the
    /// preview would measure the correction already applied and then correct
    /// it again, so a second press would keep leaning the photo further over.
    /// Returns false when the frame has no usable straight edges (a sky, a
    /// close-up of fur), because moving a photo on no evidence is worse than
    /// leaving it alone; the caller says so rather than silently doing nothing.
    @discardableResult
    func applyUpright(_ mode: UprightMode) -> Bool {
        // The original only. Falling back to the edited preview would measure
        // the correction already applied and correct it again — the compounding
        // bug the comment above exists to prevent — so a missing original is a
        // refusal, not a substitution.
        guard let cgImage = originalPreviewImage?.cgImage else { return false }
        uprightSolveCount += 1
        guard let suggestion = UprightAnalyzer.analyze(
            CIImage(cgImage: cgImage),
            mode: mode,
            context: Self.uprightContext
        ) else { return false }
        storeUpright(suggestion, mode: mode)
        return true
    }

    /// Keeps a solved Upright pass as the recipe's mode plus solved transform,
    /// apart from the Geometry sliders, which add on top and are left alone
    /// (FS-03.15b §4). Solved here, once — the render reads the stored
    /// transform and never analyses.
    func storeUpright(_ suggestion: UprightSuggestion, mode: UprightMode) {
        recordHistory()
        recipe.upright.mode = PhotoUprightMode(mode)
        recipe.upright.solved = suggestion.transform(for: mode)
        scheduleRender()
    }

    // MARK: Upright Guided (FS-03.15b §4)

    /// "Up to 4 guides" after a fifth was refused; cleared by the next change.
    private(set) var uprightGuideNotice: String?

    /// The photo's own width over height — what guides are solved against.
    private var uprightSourceAspect: Double {
        guard let size = originalPreviewImage?.size, size.height > 0 else {
            return Double(previewAspectRatio)
        }
        return Double(size.width / size.height)
    }

    /// Switches Upright to Guided, keeping any guides already drawn.
    func enterUprightGuided() {
        guard recipe.upright.mode != .guided else { return }
        recordHistory()
        recipe.upright.mode = .guided
        solveGuides()
    }

    /// One new guide, one undo step. Refused past four, with the rule said.
    @discardableResult
    func addUprightGuide(from start: NormalizedPoint, to end: NormalizedPoint) -> Bool {
        guard recipe.upright.guides.count < PhotoUprightRecipe.maximumGuides else {
            uprightGuideNotice = "Up to 4 guides"
            return false
        }
        uprightGuideNotice = nil
        recordHistory()
        recipe.upright.mode = .guided
        recipe.upright.guides.append(PhotoUprightGuide(start: start, end: end))
        solveGuides()
        return true
    }

    /// Moves one end of a guide. Wrap a drag in `beginContinuousChange` /
    /// `endContinuousChange` so the whole drag is one undo step.
    func moveUprightGuide(at index: Int, end isEnd: Bool, to point: NormalizedPoint) {
        guard recipe.upright.guides.indices.contains(index) else { return }
        if isEnd {
            recipe.upright.guides[index].end = point
        } else {
            recipe.upright.guides[index].start = point
        }
        solveGuides()
    }

    /// Clear Guides: every guide at once, one step.
    func clearUprightGuides() {
        guard !recipe.upright.guides.isEmpty else { return }
        uprightGuideNotice = nil
        recordHistory()
        recipe.upright.guides = []
        solveGuides()
    }

    private func solveGuides() {
        recipe.upright.solved = UprightGuidedSolver.solve(recipe.upright.guides, aspect: uprightSourceAspect)
        scheduleRender()
    }

    /// Where Geometry puts the photo's points, in the photo's own
    /// 0…1 top-left space — for drawing guides over the corrected picture.
    private var uprightMap: (map: GeoForwardMap, extent: CGRect) {
        let extent = CGRect(x: 0, y: 0, width: uprightSourceAspect * 1000, height: 1000)
        return (GeoForwardMap(adjustments: recipe.adjustments, upright: recipe.upright.solved, extent: extent), extent)
    }

    /// The crop window over the corrected frame, when it is a plain window —
    /// no straighten, turn or flip. Guides follow that one; a turned crop is
    /// drawn as though uncropped.
    private var uprightCropWindow: NormalizedRect {
        // Transform shows the whole photo with the frame drawn over it.
        guard selectedTool != .crop else { return .full }
        let crop = recipe.crop
        guard crop.straightenDegrees == 0, crop.quarterTurns % 4 == 0, !crop.flippedHorizontally else {
            return .full
        }
        return crop.rect
    }

    /// Photo point → where it shows on the stage, 0…1 top-left over the
    /// picture as displayed.
    func uprightDisplayPoint(for point: NormalizedPoint) -> NormalizedPoint {
        let (map, extent) = uprightMap
        let shown = map.apply(CGPoint(x: point.x * extent.width, y: (1 - point.y) * extent.height))
        let window = uprightCropWindow
        let x = Double(shown.x / extent.width), y = 1 - Double(shown.y / extent.height)
        return NormalizedPoint(x: (x - window.x) / window.width, y: (y - window.y) / window.height)
    }

    /// Stage point → the photo point under it.
    func uprightPhotoPoint(forDisplay point: NormalizedPoint) -> NormalizedPoint {
        let (map, extent) = uprightMap
        let window = uprightCropWindow
        let x = window.x + point.x * window.width, y = window.y + point.y * window.height
        let photo = map.inverse(CGPoint(x: x * extent.width, y: (1 - y) * extent.height))
        return NormalizedPoint(x: Double(photo.x / extent.width), y: 1 - Double(photo.y / extent.height))
    }

    /// How many times this editor has analysed the photo for Upright. The
    /// proof that a render never re-solves (FS-03.15b AC-27).
    private(set) var uprightSolveCount = 0

    /// Effects › Vignette › Style — one history step per change.
    func setVignetteStyle(_ style: PhotoVignetteStyle) {
        guard recipe.vignetteStyle != style else { return }
        recordHistory()
        recipe.vignetteStyle = style
        scheduleRender()
    }

    /// Clears everything Upright can set, so "off" is one press rather than
    /// three sliders dragged back to zero.
    func resetUpright() {
        guard hasUpright else { return }
        recordHistory()
        recipe.upright = .identity
        scheduleRender()
    }

    var hasUpright: Bool {
        !recipe.upright.isIdentity
    }

    // MARK: Snapshots (FS-03.18 §5)

    /// Set by the screen; nil in previews and tests without a database.
    @ObservationIgnored var snapshotStore: EditorSnapshotStore?
    private(set) var snapshots: [EditorSnapshot] = []

    func loadSnapshots() {
        guard let snapshotStore else { return }
        let photoId = origin.id
        snapshots = (try? snapshotStore.snapshots(photoId: photoId)) ?? []
    }

    /// Keeps the current recipe under `name` (a date when empty).
    func addSnapshot(named name: String) {
        guard let snapshotStore else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? Date().formatted(date: .abbreviated, time: .shortened) : trimmed
        if (try? snapshotStore.add(name: title, recipe: recipe, photoId: origin.id)) != nil {
            loadSnapshots()
        }
    }

    /// Goes back to a snapshot — one History step, so it can be undone. The
    /// photo's own source fields stay what they are now.
    func applySnapshot(_ snapshot: EditorSnapshot) {
        recordHistory()
        let source = recipe.source
        let filename = recipe.sourceFilename
        let sourceAssetIdentifier = recipe.sourceAssetIdentifier
        recipe = snapshot.recipe
        recipe.source = source
        recipe.sourceFilename = filename
        recipe.sourceAssetIdentifier = sourceAssetIdentifier
        repairSelection()
        scheduleRender()
    }

    func deleteSnapshot(_ snapshot: EditorSnapshot) {
        try? snapshotStore?.delete(id: snapshot.id)
        loadSnapshots()
    }

    func jumpToHistoryStep(_ index: Int) {
        guard let recipe = history.jump(to: index, current: recipe) else { return }
        self.recipe = recipe
        repairSelection()
        scheduleRender()
    }

    // MARK: - Color tab (global-only: mixer, point color, grading)

    func calibrationValue(_ control: EditorCalibrationControl) -> Double {
        recipe.color.calibration[keyPath: control.keyPath]
    }

    /// One Calibration slider; a drag between `beginContinuousChange` and
    /// `endContinuousChange` is one history step (AC-14).
    func setCalibrationValue(_ value: Double, for control: EditorCalibrationControl) {
        if !isContinuousChange { recordHistory() }
        recipe.color.calibration[keyPath: control.keyPath] = min(1, max(-1, value))
        scheduleRender()
    }

    func resetCalibration() {
        guard !recipe.color.calibration.isIdentity else { return }
        recordHistory()
        recipe.color.calibration = .identity
        scheduleRender()
    }

    /// Black & White is on: the B&W Mix replaces the HSL Mixer, and HSL and
    /// Point Color do not render (FS-03.15a §2).
    var isBlackAndWhite: Bool { recipe.adjustments.blackAndWhite >= 0.5 }

    /// What the HSL Mixer and Point Color rows say while Black & White is on.
    static let offInBlackAndWhite = "Off while Black & White is on"

    func grayMixerValue(_ band: ColorMixerBand) -> Double {
        recipe.color.grayMixer[band]
    }

    func setGrayMixerValue(_ value: Double, band: ColorMixerBand) {
        if !isContinuousChange { recordHistory() }
        recipe.color.grayMixer[band] = min(1, max(-1, value))
        scheduleRender()
    }

    func mixerValue(band: ColorMixerBand, property: ColorMixerProperty) -> Double {
        recipe.color.mixer[band][property]
    }

    func setMixerValue(_ value: Double, band: ColorMixerBand, property: ColorMixerProperty) {
        if !isContinuousChange { recordHistory() }
        recipe.color.mixer[band][property] = min(1, max(-1, value))
        scheduleRender()
    }

    /// `nil` resets all 24 sliders, a property resets its 8.
    func resetColorMixer(property: ColorMixerProperty?) {
        recordHistory()
        if let property {
            for band in ColorMixerBand.allCases {
                recipe.color.mixer[band][property] = 0
            }
        } else {
            recipe.color.mixer = .identity
        }
        scheduleRender()
    }

    var pointColors: [PointColorAdjustment] { recipe.color.points }

    var selectedPointColor: PointColorAdjustment? {
        recipe.color.points.first { $0.id == selectedPointColorID }
    }

    var canAddPointColor: Bool {
        recipe.color.points.count < PointColorAdjustment.maximumCount
    }

    /// Samples the edited preview at the tapped spot (Lightroom semantics: you
    /// pick the color you currently see; the reference is never resampled when
    /// upstream edits change) and starts a new point selected.
    func addPointColor(sampledAt point: NormalizedPoint) {
        guard canAddPointColor,
              let sample = samplePreviewColor(at: point)
        else { return }
        recordHistory()
        let hsv = ColorRenderMath.hsv(
            fromRed: sample.red,
            green: sample.green,
            blue: sample.blue
        )
        let pointColor = PointColorAdjustment(
            referenceHue: hsv.hue,
            referenceSaturation: hsv.saturation,
            referenceValue: hsv.value
        )
        recipe.color.points.append(pointColor)
        selectedPointColorID = pointColor.id
        scheduleRender()
    }

    func removePointColor(id: UUID) {
        guard recipe.color.points.contains(where: { $0.id == id }) else { return }
        recordHistory()
        recipe.color.points.removeAll { $0.id == id }
        if selectedPointColorID == id {
            selectedPointColorID = recipe.color.points.last?.id
        }
        scheduleRender()
    }

    func updateSelectedPointColor(_ mutate: (inout PointColorAdjustment) -> Void) {
        guard let index = recipe.color.points.firstIndex(where: {
            $0.id == selectedPointColorID
        }) else { return }
        if !isContinuousChange { recordHistory() }
        mutate(&recipe.color.points[index])
        scheduleRender()
    }

    /// Live readout under the eyedropper, for the loupe: the color itself and its
    /// sRGB hex, read in one pass so a dragging finger never decodes the same
    /// pixel twice a frame.
    func previewColorReadout(at point: NormalizedPoint) -> (color: Color, hex: String)? {
        guard let sample = samplePreviewColor(at: point) else { return nil }
        let byte = { (value: Double) in Int((min(1, max(0, value)) * 255).rounded()) }
        return (
            Color(red: sample.red, green: sample.green, blue: sample.blue),
            String(format: "#%02X%02X%02X", byte(sample.red), byte(sample.green), byte(sample.blue))
        )
    }

    func gradingWheel(_ region: ColorGradingRegion) -> ColorGradingAdjustments.Wheel {
        recipe.color.grading[region]
    }

    func setGradingHueSat(region: ColorGradingRegion, hue: Double, saturation: Double) {
        if !isContinuousChange { recordHistory() }
        recipe.color.grading[region].hue = min(360, max(0, hue))
        recipe.color.grading[region].saturation = min(1, max(0, saturation))
        scheduleRender()
    }

    func setGradingLuminance(region: ColorGradingRegion, _ value: Double) {
        if !isContinuousChange { recordHistory() }
        recipe.color.grading[region].luminance = min(1, max(-1, value))
        scheduleRender()
    }

    func setGradingBlending(_ value: Double) {
        if !isContinuousChange { recordHistory() }
        recipe.color.grading.blending = min(1, max(0, value))
        scheduleRender()
    }

    func setGradingBalance(_ value: Double) {
        if !isContinuousChange { recordHistory() }
        recipe.color.grading.balance = min(1, max(-1, value))
        scheduleRender()
    }

    func resetColorGrading(region: ColorGradingRegion) {
        recordHistory()
        recipe.color.grading[region] = .identity
        scheduleRender()
    }

    /// Color Mixer's ↺: the mixer showing — the B&W mixer when Black & White
    /// is on, the colour one otherwise — back to flat, one history step.
    func resetMixerSection() {
        if isBlackAndWhite {
            guard recipe.color.grayMixer != PhotoEditRecipe.identity.color.grayMixer else { return }
            recordHistory()
            recipe.color.grayMixer = PhotoEditRecipe.identity.color.grayMixer
        } else {
            guard recipe.color.mixer != PhotoEditRecipe.identity.color.mixer else { return }
            recordHistory()
            recipe.color.mixer = PhotoEditRecipe.identity.color.mixer
        }
        scheduleRender()
    }

    /// Point Color's ↺: every picked colour gone, one history step.
    func removeAllPointColors() {
        guard !recipe.color.points.isEmpty else { return }
        recordHistory()
        recipe.color.points = []
        selectedPointColorID = nil
        scheduleRender()
    }

    func chooseCropAspect(_ aspect: CropAspect, imageAspect _: Double?) {
        guard recipe.crop.aspect != aspect else { return }
        recordHistory()
        recipe.crop.aspect = aspect
        switch aspect {
        case .free:
            // Unlocking a ratio leaves the frame alone; there is nothing to fit.
            break
        case .original:
            // `Original` means the whole frame back, the way Photos reads it —
            // fitting the image's own ratio inside whatever frame was there just
            // made the chip a shrink button. On a turned photo: the whole
            // photo carried to the angle, so the ratio stays the photo's own.
            recipe.crop.rect = RotatedCropFit.rect(
                .full,
                from: 0,
                to: recipe.crop.straightenDegrees,
                imageAspect: effectiveImageAspect
            )
        default:
            guard let ratio = aspect.ratio, ratio > 0 else { break }
            // Equal area, not inscribed: see `CropFrameGeometry`.
            recipe.crop.rect = CropFrameGeometry.rect(
                matchingRatio: ratio,
                keepingAreaOf: recipe.crop.rect,
                imageAspect: cropSpaceAspect
            )
        }
        recipe.crop.rect = RotatedCropFit.fitted(
            recipe.crop.rect,
            imageAspect: effectiveImageAspect,
            degrees: recipe.crop.straightenDegrees
        )
        scheduleRender()
    }

    func setCropRect(_ rect: NormalizedRect) {
        if !isContinuousChange { recordHistory() }
        recipe.crop.rect = RotatedCropFit.fitted(
            constrainedCropRect(rect),
            imageAspect: effectiveImageAspect,
            degrees: recipe.crop.straightenDegrees
        )
        scheduleRender()
    }

    /// Updates a corner while keeping its opposite corner fixed. The previous
    /// crop implementation constrained every drag around the moving rectangle's
    /// center, which made both sides drift and could make the frame jump across
    /// the image while a finger was still down.
    func setCropCorner(
        _ point: NormalizedPoint,
        fixedAnchor: NormalizedPoint,
        movesRight: Bool,
        movesDown: Bool
    ) {
        if !isContinuousChange { recordHistory() }

        let horizontalDirection = movesRight ? 1.0 : -1.0
        let verticalDirection = movesDown ? 1.0 : -1.0
        let maximumWidth = movesRight ? 1 - fixedAnchor.x : fixedAnchor.x
        let maximumHeight = movesDown ? 1 - fixedAnchor.y : fixedAnchor.y
        var width = min(
            maximumWidth,
            max(0.05, (point.x - fixedAnchor.x) * horizontalDirection)
        )
        var height = min(
            maximumHeight,
            max(0.05, (point.y - fixedAnchor.y) * verticalDirection)
        )

        if let ratio = requestedCropRatio {
            let normalizedRatio = ratio / max(0.0001, cropSpaceAspect)
            if width / max(0.0001, height) > normalizedRatio {
                height = width / normalizedRatio
            } else {
                width = height * normalizedRatio
            }
            let scale = min(
                1,
                min(
                    maximumWidth / max(0.0001, width),
                    maximumHeight / max(0.0001, height)
                )
            )
            width *= scale
            height *= scale
        }

        recipe.crop.rect = onTurnedPhoto(NormalizedRect(
            x: movesRight ? fixedAnchor.x : fixedAnchor.x - width,
            y: movesDown ? fixedAnchor.y : fixedAnchor.y - height,
            width: width,
            height: height
        ))
        scheduleRender()
    }

    /// Drags one edge of the crop frame, keeping the opposite edge where it is.
    /// `position` is the new edge position in normalized image coordinates.
    func setCropEdge(_ edge: CropEdge, position: Double) {
        if !isContinuousChange { recordHistory() }
        let current = recipe.crop.rect
        let minimum = 0.05
        var rect = current
        switch edge {
        case .left:
            let maximumX = current.x + current.width - minimum
            let x = min(maximumX, max(0, position))
            rect.x = x
            rect.width = current.x + current.width - x
        case .right:
            let maximumEdge = min(1, max(current.x + minimum, position))
            rect.width = maximumEdge - current.x
        case .top:
            let maximumY = current.y + current.height - minimum
            let y = min(maximumY, max(0, position))
            rect.y = y
            rect.height = current.y + current.height - y
        case .bottom:
            let maximumEdge = min(1, max(current.y + minimum, position))
            rect.height = maximumEdge - current.y
        }

        // With a locked ratio, trimming one side has to resize the other axis
        // too. The axis that was not dragged grows or shrinks around its centre
        // and is then clamped back inside the image.
        if let ratio = requestedCropRatio {
            let normalizedRatio = ratio / max(0.0001, cropSpaceAspect)
            if edge.isHorizontal {
                let height = min(1, rect.width / normalizedRatio)
                let centerY = current.y + current.height / 2
                rect.height = height
                rect.y = min(1 - height, max(0, centerY - height / 2))
                rect.width = height * normalizedRatio
                if edge == .left { rect.x = current.x + current.width - rect.width }
            } else {
                let width = min(1, rect.height * normalizedRatio)
                let centerX = current.x + current.width / 2
                rect.width = width
                rect.x = min(1 - width, max(0, centerX - width / 2))
                rect.height = width / normalizedRatio
                if edge == .top { rect.y = current.y + current.height - rect.height }
            }
        }

        recipe.crop.rect = onTurnedPhoto(clampedInsideImage(rect))
        scheduleRender()
    }

    /// Moves the whole crop frame without resizing it — dragging inside the frame,
    /// the way Photos does it.
    func moveCropRect(dx: Double, dy: Double) {
        if !isContinuousChange { recordHistory() }
        var rect = recipe.crop.rect
        rect.x = min(1 - rect.width, max(0, rect.x + dx))
        rect.y = min(1 - rect.height, max(0, rect.y + dy))
        recipe.crop.rect = onTurnedPhoto(rect)
        scheduleRender()
    }

    private func clampedInsideImage(_ rect: NormalizedRect) -> NormalizedRect {
        var result = rect
        result.width = min(1, max(0.05, result.width))
        result.height = min(1, max(0.05, result.height))
        result.x = min(1 - result.width, max(0, result.x))
        result.y = min(1 - result.height, max(0, result.y))
        return result
    }

    /// The frame a drag proposes, or as far towards it as stays on the turned
    /// photo (FS-03.17 §5 D11).
    private func onTurnedPhoto(_ proposed: NormalizedRect) -> NormalizedRect {
        RotatedCropFit.furthestInside(
            from: recipe.crop.rect,
            toward: proposed,
            imageAspect: effectiveImageAspect,
            degrees: recipe.crop.straightenDegrees
        )
    }

    /// Turns the photo; the frame shrinks about its centre only as far as it
    /// must to stay on the photo, measured from where the gesture began.
    func setStraighten(_ degrees: Double) {
        if !isContinuousChange {
            recordHistory()
            straightenBase = nil
        }
        let base = straightenBase ?? RotatedCropFit.turnBase(
            recipe.crop.rect,
            degrees: recipe.crop.straightenDegrees,
            imageAspect: effectiveImageAspect
        )
        if isContinuousChange { straightenBase = base }
        let angle = min(45, max(-45, degrees))
        recipe.crop.rect = RotatedCropFit.rect(
            base.rect,
            from: base.degrees,
            to: angle,
            imageAspect: effectiveImageAspect
        )
        recipe.crop.straightenDegrees = angle
        scheduleRender()
    }

    /// Straighten's Auto (FS-03.13b §3, chosen E3): Upright's Level pass,
    /// written into the crop's angle — Straighten belongs to the crop and does
    /// not travel with Copy Edits, where Geometry would. Geometry and Upright
    /// are left as they are. False when the photo has no line to work from.
    func autoStraighten() -> Bool {
        guard let cgImage = originalPreviewImage?.cgImage else { return false }
        let suggestion = UprightAnalyzer.analyze(CIImage(cgImage: cgImage), mode: .level, context: Self.uprightContext)
        return applyStraightenAuto(suggestion)
    }

    /// `autoStraighten` after the analysis: the seam the tests drive.
    func applyStraightenAuto(_ suggestion: UprightSuggestion?) -> Bool {
        guard let suggestion, abs(suggestion.rotate) > 0.001 else { return false }
        // The analysis reads the photo before the flip; the angle turns what
        // is shown, after it.
        let degrees = recipe.crop.flippedHorizontally ? -suggestion.rotationDegrees : suggestion.rotationDegrees
        beginContinuousChange()
        setStraighten(degrees)
        endContinuousChange()
        return true
    }

    /// The Straighten Tool's ruler lifted (FS-03.13b §3): one history step.
    func straighten(byRuler correction: Double) {
        let angle = StraightenToolMath.angle(current: recipe.crop.straightenDegrees, adding: correction)
        guard angle != recipe.crop.straightenDegrees else { return }
        beginContinuousChange()
        setStraighten(angle)
        endContinuousChange()
    }

    /// The framing the Crop tab opened on, plus how deep the undo stack was then —
    /// a cancelled session has to drop its own history entries too, or undo would
    /// step back into frames that no longer exist.
    private struct CropSession {
        let crop: PhotoCropRecipe
        let undoDepth: Int
    }

    /// Opened on entry to the Crop tab. Drags keep writing straight into the recipe
    /// so the preview stays live; the snapshot is what makes leaving reversible.
    private func beginCropSession() {
        guard cropSession == nil else { return }
        cropSession = CropSession(crop: recipe.crop, undoDepth: history.undoDepth)
    }

    /// `Done`, and any save: the draft framing is the framing from now on.
    func commitCropSession() {
        cropSession = nil
    }

    /// Leaving Crop any other way — another tab, or the session being closed under
    /// it — puts the framing back. A crop the user never confirmed must not ride
    /// along into the saved image. Only `crop` is restored: anything else the session
    /// touched (an undo that reached back past the frame) is the user's, not ours.
    // MARK: Stage-mode sessions

    /// What the recipe looked like when the current stage mode opened, with the
    /// undo depth to rewind to. Mask and Markup write straight into the recipe
    /// as the user paints, so Cancel needs the picture of the world from before
    /// — the same trick the crop session already plays with the frame.
    @ObservationIgnored private var stageEntry: (recipe: PhotoEditRecipe, undoDepth: Int)?

    /// Called as a stage mode opens. Harmless to call twice: the first snapshot
    /// is the one Cancel should return to.
    func beginStageSession() {
        guard stageEntry == nil else { return }
        stageEntry = (recipe, history.undoDepth)
    }

    /// Apply — the work stays, the snapshot goes.
    func clearStageEntry() {
        stageEntry = nil
    }

    /// A tool is open: its entry is kept for ✕.
    var isInStageSession: Bool { stageEntry != nil }

    /// The open tool changed something — ✕ asks before throwing it away.
    var stageHasChanges: Bool {
        guard let entry = stageEntry else { return false }
        return history.undoDepth > entry.undoDepth || recipe != entry.recipe
    }

    /// The system is short of memory (FS-03.13a §6): let go of what can be
    /// rebuilt — thumbnails, the visualise maps — and keep the recipe, the
    /// history and the open tool exactly as they are.
    func handleMemoryWarning() {
        filterThumbnails = [:]
        lutThumbnails = [:]
        maskThumbnails = [:]
        placeholderImage = nil
    }

    /// Cancel — put back what the mode found, and take its steps out of History
    /// so undo does not walk back through work the user just discarded.
    func restoreStageEntry() {
        guard let entry = stageEntry else { return }
        stageEntry = nil
        history.rewind(toUndoDepth: entry.undoDepth)
        guard recipe != entry.recipe else { return }
        recipe = entry.recipe
        scheduleRender()
    }

    // MARK: Curve tool session

    /// What the recipe looked like when the phone's Curve tool opened
    /// (FS-03.13b §2). Its own snapshot, not `stageEntry`: a mask's Edit Curve
    /// opens inside the Mask tool, and the curve's ✕ must not take the mask's
    /// work with it.
    @ObservationIgnored private var curveEntry: (recipe: PhotoEditRecipe, undoDepth: Int)?

    func beginCurveSession() {
        guard curveEntry == nil else { return }
        curveEntry = (recipe, history.undoDepth)
    }

    /// ✓ — the curve stays, the snapshot goes.
    func applyCurveSession() {
        curveEntry = nil
    }

    var isInCurveSession: Bool { curveEntry != nil }

    /// The Curve tool changed something — ✕ asks first.
    var curveHasChanges: Bool {
        guard let entry = curveEntry else { return false }
        return history.undoDepth > entry.undoDepth || recipe != entry.recipe
    }

    /// ✕ — the curve as it was when the tool opened, and its steps out of
    /// History.
    func cancelCurveSession() {
        guard let entry = curveEntry else { return }
        curveEntry = nil
        history.rewind(toUndoDepth: entry.undoDepth)
        guard recipe != entry.recipe else { return }
        recipe = entry.recipe
        scheduleRender()
    }

    // MARK: Lens profile

    /// What EXIF says about the lens, read once when the source loads.
    @ObservationIgnored private var lensQuery = LensQuery()
    /// What the file says about its lens, read once when it opens.
    struct LensFacts {
        var embedded: EmbeddedLensCorrection?
        var embeddedLensName: String?
        var decoderSupportsLensCorrection: Bool
        var isJPEGCorrectedInCamera: Bool
    }

    @ObservationIgnored private var lensFacts = LensFacts(
        embedded: nil, embeddedLensName: nil, decoderSupportsLensCorrection: false, isJPEGCorrectedInCamera: false
    )

    /// The resolver's inputs from the file's facts; the Lensfun lens is added
    /// by the caller.
    private func lensInputs() -> LensCorrectionInputs {
        Self.lensInputs(facts: lensFacts, isRAW: isRAWSource, hasLoadedSource: loadedSource != nil)
    }

    nonisolated static func lensInputs(facts: LensFacts, isRAW: Bool, hasLoadedSource: Bool) -> LensCorrectionInputs {
        var inputs = LensCorrectionInputs(isRAW: isRAW)
        if let embedded = facts.embedded {
            var aspects: Set<LensCorrectionAspect> = []
            if embedded.hasDistortion { aspects.insert(.distortion) }
            if embedded.hasVignetting { aspects.insert(.vignetting) }
            if embedded.hasChromaticAberration { aspects.insert(.chromaticAberration) }
            inputs.embeddedAspects = aspects
            inputs.embeddedLensName = facts.embeddedLensName
        }
        // Before the file has been read, a RAW is assumed decodable with
        // Apple's correction, as it always was.
        inputs.decoderSupportsLensCorrection = facts.decoderSupportsLensCorrection || (isRAW && !hasLoadedSource)
        inputs.isJPEGCorrectedInCamera = facts.isJPEGCorrectedInCamera
        return inputs
    }

    /// A RAW's lens sources as resolved when it opened — rendered, but not
    /// written into the recipe until the first edit (E19). Nil for JPEG and
    /// HEIC, which start with correction off.
    var sessionLensChoice: PhotoLensProfileChoice?

    /// The Lensfun row EXIF points to, or nil when nothing fits (FS-03.11 AC-15).
    private(set) var lensProfileMatch: LensProfileMatch?
    /// The mount of the body the photo came from, for the picker's first section.
    private(set) var lensCameraMount: String?

    /// The lens the recipe is corrected with, if any.
    var lensProfileLens: LensfunLens? {
        recipe.lensProfile?.lensID.flatMap { LensProfileLibrary.shared.lens(id: $0) }
    }

    /// What `resolveLensProfile` reads off a loaded file. Its own type so the
    /// multi-photo preloader draws a RAW with the same lens source the editor
    /// will open it with (FS-03.09b §2) — otherwise the cached preview and the
    /// editor's first settle would differ by a distortion correction.
    struct ResolvedLens {
        let query: LensQuery
        let match: LensProfileMatch?
        let mount: String?
        let facts: LensFacts
        /// `sessionLensChoice` for a RAW, nil for anything else.
        let sessionChoice: PhotoLensProfileChoice?
    }

    /// Off the main actor: the first call decodes the ~800KB table.
    nonisolated static func resolveLens(for info: PhotoRenderSourceInfo) async -> ResolvedLens {
        let query = LensQuery(properties: info.properties)
        let isRAW = info.isRAW
        let url = info.url
        // RAW goes through Lensfun too now (FS-03.16a §2); the decoder's
        // own correction is only the fallback.
        return await Task.detached(priority: .utility) {
            let library = LensProfileLibrary.shared
            let match = LensProfileMatcher(library: library).match(query)
            let facts = LensFacts(
                // The maker's own data (16a §1) — RAW only, read once and kept
                // for the renderer.
                embedded: isRAW ? EmbeddedLensDataCache.shared.correction(for: url) : nil,
                embeddedLensName: query.lensModel,
                decoderSupportsLensCorrection: isRAW
                    ? (CIRAWFilter(imageURL: url)?.isLensCorrectionSupported ?? false)
                    : false,
                isJPEGCorrectedInCamera: isRAW
                    ? false
                    : (EmbeddedLensDataReader.isCorrectedInCamera(url: url) ?? false)
            )
            var sessionChoice: PhotoLensProfileChoice?
            if isRAW {
                var inputs = lensInputs(facts: facts, isRAW: true, hasLoadedSource: true)
                inputs.lensfunLens = match?.lens
                inputs.cameraCropFactor = match?.cameraCropFactor ?? LensProfileMatcher().cameraCropFactor(query)
                sessionChoice = LensCorrectionResolver.resolve(inputs).choice
            }
            return ResolvedLens(
                query: query,
                match: match,
                mount: library.camera(make: query.cameraMake, model: query.cameraModel)?.mount,
                facts: facts,
                sessionChoice: sessionChoice
            )
        }.value
    }

    private func resolveLensProfile(for info: PhotoRenderSourceInfo) async {
        lensQuery = LensQuery(properties: info.properties)
        let resolved = await Self.resolveLens(for: info)
        lensProfileMatch = resolved.match
        lensCameraMount = resolved.mount
        lensFacts = resolved.facts
        sessionLensChoice = resolved.sessionChoice
        scheduleRender()
    }

    /// What corrects this photo and what the Optics status row says
    /// (FS-03.16 §3, 16b §2). A stored choice wins — the data refreshing
    /// must not quietly change an edited photo — and a stored lens the table
    /// no longer has is no profile, not the nearest guess (AC-6). With no
    /// choice yet, a JPEG shows the lens EXIF points to and a RAW falls to
    /// Apple's correction.
    var lensCorrectionResolution: LensCorrectionResolution {
        var inputs = lensInputs()
        inputs.cameraCropFactor = LensProfileMatcher().cameraCropFactor(lensQuery)
        if let stored = recipe.lensProfile ?? sessionLensChoice {
            inputs.lensfunLens = stored.lensID.flatMap { LensProfileLibrary.shared.lens(id: $0) }
            inputs.lensfunChosenByUser = !stored.isAutomatic
            inputs.cameraCropFactor = stored.cameraCropFactor
        } else if !isRAWSource {
            inputs.lensfunLens = lensProfileMatch?.lens
        }
        return LensCorrectionResolver.resolve(inputs)
    }

    /// The one Lens Correction switch (FS-03.16a §6): on for a RAW by
    /// default; a JPEG is on once it has a lens to correct with.
    var isLensCorrectionOn: Bool {
        recipe.adjustments.lensCorrection >= 0.5 && (isRAWSource || recipe.lensProfile != nil)
    }

    /// Flips the switch, one step. A JPEG switched on with no lens yet takes
    /// the one found from EXIF.
    func setLensCorrectionEnabled(_ isOn: Bool) {
        recordHistory()
        recipe.adjustments.lensCorrection = isOn ? 1 : 0
        if isOn, recipe.lensProfile == nil, !isRAWSource, let match = lensProfileMatch {
            recipe.lensProfile = PhotoLensProfileChoice(
                lensID: match.lens.id,
                cameraCropFactor: match.cameraCropFactor,
                isAutomatic: true
            )
        }
        scheduleRender()
    }

    /// A lens the user picked, for when EXIF found none or the wrong one.
    /// Wins over the file's own data for what the lens covers (16b AC-b9).
    func chooseLensProfile(_ lens: LensfunLens) {
        recordHistory()
        recipe.adjustments.lensCorrection = 1
        var inputs = lensInputs()
        inputs.lensfunLens = lens
        inputs.lensfunChosenByUser = lens.id != lensProfileMatch?.lens.id || isRAWSource && hasEmbeddedLensData
        inputs.cameraCropFactor = LensProfileMatcher().cameraCropFactor(lensQuery)
        recipe.lensProfile = LensCorrectionResolver.resolve(inputs).choice
        scheduleRender()
    }

    /// The file carries the maker's own correction data (source 1).
    var hasEmbeddedLensData: Bool { isRAWSource && !(lensFacts.embedded?.isEmpty ?? true) }

    /// "Use Lens Data Found in Photo" (16b AC-b9): back to the file's data,
    /// Lensfun filling only what it lacks. One step.
    func useEmbeddedLensData() {
        guard hasEmbeddedLensData else { return }
        recordHistory()
        var inputs = lensInputs()
        inputs.lensfunLens = lensProfileMatch?.lens
        inputs.cameraCropFactor = lensProfileMatch?.cameraCropFactor ?? LensProfileMatcher().cameraCropFactor(lensQuery)
        recipe.lensProfile = LensCorrectionResolver.resolve(inputs).choice
        scheduleRender()
    }

    /// Whether a profile-strength slider does anything on this photo: the
    /// switch on and its aspect corrected by source 1 or 2 (16b §2).
    func isLensStrengthLive(_ kind: PhotoAdjustmentKind) -> Bool {
        let aspect: LensCorrectionAspect
        switch kind {
        case .lensDistortionScale: aspect = .distortion
        case .lensVignettingScale: aspect = .vignetting
        case .lensChromaticAberrationScale: aspect = .chromaticAberration
        default: return true
        }
        return isLensCorrectionOn && lensCorrectionResolution.liveAspects.contains(aspect)
    }

    // MARK: Healing

    /// The spot the panel's sliders and Delete act on.
    var selectedHealingSpotID: UUID?
    /// What a new spot is made with. Changing either also changes the selected
    /// spot, so the panel reads as "this spot" once one is picked.
    var healingMode: PhotoHealingMode = .heal
    var healingRadius = 0.03
    var healingFeather = 0.5
    var healingOpacity = 1.0

    // MARK: Red Eye (FS-03.15c §4)

    /// The Heal panel's third mode: a tap fixes an eye instead of making a
    /// spot.
    var isRedEyeMode = false
    var redEyePupilSize = 0.5
    var redEyeDarken = 0.5
    var selectedRedEyeID: UUID?

    var selectedRedEye: PhotoRedEyeSpot? {
        guard let id = selectedRedEyeID else { return nil }
        return recipe.redEyes.first { $0.id == id }
    }

    /// A Red Eye spot for a tap: on the pupil Vision finds near the finger,
    /// or right where the finger was. One undo step.
    func addRedEye(at point: NormalizedPoint) {
        let pupils = originalPreviewImage?.cgImage.map(RedEyeLocator.pupils(in:)) ?? []
        addRedEye(at: point, pupils: pupils)
    }

    /// The same with the pupils given — what the tests hand in, since no
    /// test may use a photo of a face.
    func addRedEye(at point: NormalizedPoint, pupils: [RedEyeLocator.Pupil]) {
        var spot = RedEyeLocator.spot(forTapAt: point, pupils: pupils, aspect: Double(previewAspectRatio))
        spot.pupilSize = redEyePupilSize
        spot.darken = redEyeDarken
        recordHistory()
        recipe.redEyes.append(spot)
        selectedRedEyeID = spot.id
        scheduleRender()
    }

    /// "No red eyes found" for 3s after a Fix Red Eye that found nothing.
    private(set) var redEyeNotice: String?
    @ObservationIgnored private var redEyeNoticeTask: Task<Void, Never>?

    /// Fix Red Eye (FS-03.15c §5): a spot on every red pupil Vision finds,
    /// skipping pupils that already have one. The whole pass is one undo
    /// step; nothing found is no step and a pill, never an alert.
    @discardableResult
    func fixRedEyes() -> Int {
        guard let cgImage = originalPreviewImage?.cgImage,
              let picture = HealingSourceFinder.Picture(cgImage, side: 1024)
        else { return fixRedEyes(pupils: [], in: nil) }
        return fixRedEyes(pupils: RedEyeLocator.pupils(in: cgImage), in: picture)
    }

    /// The same with the pupils and picture given — what the tests hand in.
    @discardableResult
    func fixRedEyes(pupils: [RedEyeLocator.Pupil], in picture: HealingSourceFinder.Picture?) -> Int {
        let red = picture.map { RedEyeLocator.redPupils(pupils, in: $0) } ?? []
        let aspect = Double(previewAspectRatio)
        let shortOverWidth = aspect >= 1 ? 1 / aspect : 1
        let shortOverHeight = aspect >= 1 ? 1 : aspect
        let fresh = red.filter { pupil in
            !recipe.redEyes.contains { spot in
                let dx = (spot.center.x - pupil.center.x) / shortOverWidth
                let dy = (spot.center.y - pupil.center.y) / shortOverHeight
                return (dx * dx + dy * dy).squareRoot() <= spot.radius
            }
        }
        guard !fresh.isEmpty else {
            showRedEyeNotice("No red eyes found")
            return 0
        }
        recordHistory()
        for pupil in fresh {
            var spot = RedEyeLocator.spot(forTapAt: pupil.center, pupils: [pupil], aspect: aspect)
            spot.pupilSize = redEyePupilSize
            spot.darken = redEyeDarken
            recipe.redEyes.append(spot)
            selectedRedEyeID = spot.id
        }
        scheduleRender()
        return fresh.count
    }

    private func showRedEyeNotice(_ text: String) {
        redEyeNoticeTask?.cancel()
        redEyeNotice = text
        redEyeNoticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.redEyeNotice = nil
        }
    }

    /// Edits one Red Eye spot; bracket a drag with begin/endContinuousChange.
    func updateRedEye(_ id: UUID, _ change: (inout PhotoRedEyeSpot) -> Void) {
        guard let index = recipe.redEyes.firstIndex(where: { $0.id == id }) else { return }
        if !isContinuousChange { recordHistory() }
        change(&recipe.redEyes[index])
        scheduleRender(delay: isContinuousChange ? .milliseconds(30) : .milliseconds(90))
    }

    func setRedEyePupilSize(_ value: Double) {
        redEyePupilSize = value
        if let id = selectedRedEyeID { updateRedEye(id) { $0.pupilSize = value } }
    }

    func setRedEyeDarken(_ value: Double) {
        redEyeDarken = value
        if let id = selectedRedEyeID { updateRedEye(id) { $0.darken = value } }
    }

    func deleteSelectedRedEye() {
        guard let id = selectedRedEyeID, let index = recipe.redEyes.firstIndex(where: { $0.id == id }) else { return }
        recordHistory()
        recipe.redEyes.remove(at: index)
        selectedRedEyeID = recipe.redEyes.last?.id
        scheduleRender()
    }

    var selectedHealingSpot: PhotoHealingSpot? {
        guard let id = selectedHealingSpotID else { return nil }
        return recipe.healing.first { $0.id == id }
    }

    /// A spot where the user tapped, filled from beside it. One history step.
    func addHealingSpot(at center: NormalizedPoint) {
        recordHistory()
        let source = PhotoHealingSpot.suggestedSource(
            for: center,
            radius: healingRadius,
            aspectRatio: Double(previewAspectRatio)
        )
        let spot = PhotoHealingSpot(
            mode: healingMode,
            center: center,
            source: source,
            radius: healingRadius,
            feather: healingFeather,
            opacity: healingOpacity
        )
        recipe.healing.append(spot)
        selectedHealingSpotID = spot.id
        scheduleRender()
    }

    /// A brush-stroke spot through `points` (the finger's path, 0…1 over the
    /// cropped frame), `radius` half its width. One undo step. The path is
    /// thinned to a point every half radius — enough to follow a wire, few
    /// enough segments for the distance map.
    func addHealingStroke(through points: [NormalizedPoint], radius: Double) {
        let aspect = Double(previewAspectRatio)
        let shortOverWidth = aspect >= 1 ? 1 / aspect : 1
        let shortOverHeight = aspect >= 1 ? 1 : aspect
        var thinned: [NormalizedPoint] = []
        for point in points {
            if let last = thinned.last {
                let dx = (point.x - last.x) / shortOverWidth, dy = (point.y - last.y) / shortOverHeight
                guard (dx * dx + dy * dy).squareRoot() >= radius / 2 else { continue }
            }
            thinned.append(point)
        }
        if let last = points.last, thinned.last != last { thinned.append(last) }
        guard let spot = PhotoHealingSpot.stroke(
            through: Array(thinned.prefix(128)),
            mode: healingMode,
            radius: radius,
            feather: healingFeather,
            opacity: healingOpacity,
            aspectRatio: aspect
        ) else { return }
        recordHistory()
        recipe.healing.append(spot)
        selectedHealingSpotID = spot.id
        scheduleRender()
    }

    /// Sources New Source has already offered each spot, so pressing again
    /// moves on rather than bouncing between the two best.
    @ObservationIgnored private var offeredSources: [UUID: [NormalizedPoint]] = [:]

    /// New Source (FS-03.15c §3): the picked spot's source moves to the next
    /// best place around it. One undo step. False when there is nowhere else.
    @discardableResult
    func findNewSource() -> Bool {
        guard let cgImage = originalPreviewImage?.cgImage,
              let picture = HealingSourceFinder.Picture(cgImage)
        else { return false }
        return findNewSource(in: picture)
    }

    /// The same, against a given picture — what the tests hand in.
    @discardableResult
    func findNewSource(in picture: HealingSourceFinder.Picture) -> Bool {
        guard let id = selectedHealingSpotID,
              let spot = recipe.healing.first(where: { $0.id == id })
        else { return false }
        let aspect = Double(picture.width) / Double(picture.height)
        let shortOverWidth = aspect >= 1 ? 1 / aspect : 1
        let shortOverHeight = aspect >= 1 ? 1 : aspect
        var offered = offeredSources[id] ?? []
        if !offered.contains(spot.source) { offered.append(spot.source) }
        func farFromOffered(_ point: NormalizedPoint) -> Bool {
            offered.allSatisfy { seen in
                let dx = (point.x - seen.x) / shortOverWidth, dy = (point.y - seen.y) / shortOverHeight
                return (dx * dx + dy * dy).squareRoot() >= spot.radius
            }
        }
        guard let next = HealingSourceFinder.candidates(for: spot, in: picture).first(where: farFromOffered)
        else { return false }
        offered.append(next)
        offeredSources[id] = offered
        updateHealingSpot(id) { $0.source = next }
        return true
    }

    /// Edits one spot. During a drag the caller brackets this with
    /// `beginContinuousChange` / `endContinuousChange`, so the whole drag is
    /// one undo step (FS-03.11 AC-2).
    func updateHealingSpot(_ id: UUID, _ change: (inout PhotoHealingSpot) -> Void) {
        guard let index = recipe.healing.firstIndex(where: { $0.id == id }) else { return }
        if !isContinuousChange { recordHistory() }
        change(&recipe.healing[index])
        scheduleRender(delay: isContinuousChange ? .milliseconds(30) : .milliseconds(90))
    }

    func selectHealingSpot(_ id: UUID?) {
        selectedHealingSpotID = id
        guard let spot = selectedHealingSpot else { return }
        // The panel follows the spot, so its sliders say what the spot is.
        healingMode = spot.mode
        healingRadius = spot.radius
        healingFeather = spot.feather
        healingOpacity = spot.opacity
    }

    func setHealingMode(_ mode: PhotoHealingMode) {
        isRedEyeMode = false
        healingMode = mode
        guard let id = selectedHealingSpotID else { return }
        updateHealingSpot(id) { $0.mode = mode }
    }

    func setHealingRadius(_ radius: Double) {
        healingRadius = radius
        guard let id = selectedHealingSpotID else { return }
        updateHealingSpot(id) { $0.radius = radius }
    }

    func setHealingFeather(_ feather: Double) {
        healingFeather = feather
        guard let id = selectedHealingSpotID else { return }
        updateHealingSpot(id) { $0.feather = feather }
    }

    func setHealingOpacity(_ opacity: Double) {
        healingOpacity = opacity
        guard let id = selectedHealingSpotID else { return }
        updateHealingSpot(id) { $0.opacity = opacity }
    }

    func deleteSelectedHealingSpot() {
        guard let id = selectedHealingSpotID,
              let index = recipe.healing.firstIndex(where: { $0.id == id })
        else { return }
        recordHistory()
        recipe.healing.remove(at: index)
        // Nothing picked afterwards (FS-03.13 AC-33): handing the selection
        // to another spot put the next Delete one tap from the wrong spot.
        selectedHealingSpotID = nil
        scheduleRender()
    }

    /// Every spot off the photo, one history step.
    /// Clear All (FS-03.15c §3): every heal, clone and Red Eye spot off the
    /// photo in one history step.
    func removeAllHealingSpots() {
        guard spotCount > 0 else { return }
        recordHistory()
        recipe.healing.removeAll()
        recipe.redEyes.removeAll()
        selectedHealingSpotID = nil
        selectedRedEyeID = nil
        scheduleRender()
    }

    /// Heal, clone and Red Eye spots together — what Clear All clears.
    var spotCount: Int { recipe.healing.count + recipe.redEyes.count }

    /// Clear All asks first once there is more than one spot to lose.
    var clearAllNeedsConfirmation: Bool { spotCount >= 2 }

    /// Show Spot Pins: off hides every spot's pin and source ring except the
    /// picked one's. A view setting, never written into the recipe.
    var showsSpotPins = true

    /// The spots whose pins are drawn on the photo.
    var pinnedSpotIDs: Set<UUID> {
        if showsSpotPins {
            return Set(recipe.healing.map(\.id) + recipe.redEyes.map(\.id))
        }
        return Set([selectedHealingSpotID, selectedRedEyeID].compactMap { $0 })
    }

    /// Every mask off the photo, one history step.
    func removeAllMasks() {
        guard !recipe.masks.isEmpty else { return }
        recordHistory()
        recipe.masks.removeAll()
        selectedMaskID = nil
        scheduleRender()
    }

    /// Every markup layer and every stroke off the photo, one history step.
    func removeAllOverlays() {
        guard !recipe.overlays.isEmpty else { return }
        recordHistory()
        recipe.overlays.removeAll()
        selectedOverlayID = nil
        scheduleRender()
    }

    func cancelCropSession() {
        guard let session = cropSession else { return }
        cropSession = nil
        history.rewind(toUndoDepth: session.undoDepth)
        guard recipe.crop != session.crop else { return }
        recipe.crop = session.crop
        scheduleRender()
    }

    /// Clears frame, straighten, rotation and flip in one step, back to how the
    /// photo came in — one tap instead of undoing every drag of the session.
    func resetCrop() {
        guard recipe.crop != .identity else { return }
        recordHistory()
        recipe.crop = .identity
        scheduleRender()
    }

    func rotate() {
        recordHistory()
        recipe.crop.quarterTurns = (recipe.crop.quarterTurns + 1) % 4
        recipe.crop.rect = RotatedCropFit.fitted(
            recipe.crop.rect,
            imageAspect: effectiveImageAspect,
            degrees: recipe.crop.straightenDegrees
        )
        scheduleRender()
    }

    func flip() {
        recordHistory()
        recipe.crop.flippedHorizontally.toggle()
        scheduleRender()
    }

    // MARK: Text and signature layers

    var selectedOverlay: PhotoOverlay? {
        guard let selectedOverlayID else { return nil }
        return recipe.overlays.first { $0.id == selectedOverlayID }
    }

    /// The cropped photo's short edge in pixels — what a text layer's size is a
    /// fraction of, and what the Size stepper counts in (FS-03.17 §5 D13).
    var overlayShortEdgePixels: Double {
        TextOverlaySizeStep.shortEdge(
            pixelWidth: pixelSize.width,
            pixelHeight: pixelSize.height,
            cropWidth: recipe.crop.rect.width,
            cropHeight: recipe.crop.rect.height
        )
    }

    /// True while a layer is selected in the Markup tab, which is also what tells the
    /// stage to hand its gestures to the layer instead of the photo.
    var isEditingOverlay: Bool {
        selectedTool == .markup && selectedOverlayID != nil
    }

    /// What a text layer actually renders, tokens expanded. The panel rows, the
    /// on-canvas proxy and the bake all read this, so the three can never disagree
    /// about what the caption says.
    func resolvedText(for overlay: PhotoOverlay) -> String {
        guard overlay.kind == .text else { return "" }
        return OverlayTokenResolver.resolve(overlay.text, values: overlayTokens)
    }

    func addTextOverlay() {
        recordHistory()
        var overlay = PhotoOverlay.text()
        overlay.fontPostScriptName = lastFont.postScriptName
        overlay.fontFamilyName = lastFont.familyName
        overlay.fill = lastFill
        recipe.overlays.append(overlay)
        selectedOverlayID = overlay.id
        // A new caption opens straight into its detail so it can be styled once the
        // words are in.
        showsOverlayDetail = true
        selectedTool = .markup
        scheduleRender()
    }

    // MARK: Inline text entry

    /// Whether the on-photo text field is up. Like `isEditingDrawing`, a light modal
    /// sub-mode of Markup: the words are typed straight over the photo, Snapseed
    /// style, instead of in a sheet that hides the picture.
    var isEditingText = false

    /// Opens the on-photo field for the selected text layer. No history step — the
    /// commit records one.
    func beginTextEntry() {
        guard selectedOverlay?.kind == .text else { return }
        isEditingText = true
    }

    /// Writes the typed words to the selected layer and closes the field.
    func commitText(_ text: String) {
        isEditingText = false
        guard let overlay = selectedOverlay, overlay.kind == .text, overlay.text != text
        else { return }
        updateSelectedOverlay { $0.text = text }
    }

    /// Closes the field without writing. The caller decides whether a still-empty new
    /// layer should be dropped.
    func endTextEntry() {
        isEditingText = false
    }

    /// Places a shape in the middle of the photo, selected but with the list
    /// still on screen — the same way a signature arrives, because both are
    /// positioned by dragging on the picture rather than by typing numbers.
    /// Lays a copied look over this photo, keeping its own framing and layers.
    /// One history step, so a paste is a single undo.
    /// Puts a whole recipe on the photo — a draft restored when a multi-photo
    /// session switches back to it, or a synced edit from a sibling. Undoable,
    /// like any other change, and a no-op when it changes nothing.
    func apply(_ newRecipe: PhotoEditRecipe) {
        guard newRecipe != recipe else { return }
        recordHistory()
        recipe = resolvingUpright(newRecipe)
        scheduleRender()
    }

    func pasteEdits(from clipboard: EditClipboard) {
        let pasted = clipboard.paste(onto: recipe)
        guard pasted != recipe else { return }
        recordHistory()
        recipe = resolvingUpright(pasted)
        scheduleRender()
    }

    /// A pasted or synced Upright mode solved on this photo, inside the step
    /// that brought it. Before the original has loaded there is nothing to
    /// read; `resolvePendingUpright` runs again once it has.
    private func resolvingUpright(_ candidate: PhotoEditRecipe) -> PhotoEditRecipe {
        guard candidate.upright.needsSolving, let cgImage = originalPreviewImage?.cgImage else { return candidate }
        uprightSolveCount += 1
        return UprightResolver.resolve(candidate, on: CIImage(cgImage: cgImage), context: Self.uprightContext)
    }

    /// A draft that arrived before the original loaded: solve it now, folded
    /// into the history step that brought the mode rather than a new one.
    private func resolvePendingUpright() {
        let resolved = resolvingUpright(recipe)
        guard resolved != recipe else { return }
        recipe = resolved
        scheduleRender()
    }

    func addShapeOverlay(_ style: OverlayShapeStyle) {
        recordHistory()
        var overlay = PhotoOverlay.shape(style)
        overlay.fill = lastFill
        recipe.overlays.append(overlay)
        selectedOverlayID = overlay.id
        showsOverlayDetail = false
        selectedTool = .markup
        scheduleRender()
    }

    func addMagnifierOverlay() {
        recordHistory()
        var overlay = PhotoOverlay.magnifier()
        overlay.fill = lastFill
        recipe.overlays.append(overlay)
        selectedOverlayID = overlay.id
        showsOverlayDetail = false
        selectedTool = .markup
        scheduleRender()
    }

    func addImageOverlay(imageID: UUID, assetIdentifier: String?) {
        recordHistory()
        let overlay = PhotoOverlay.image(id: imageID, assetIdentifier: assetIdentifier)
        recipe.overlays.append(overlay)
        selectedOverlayID = overlay.id
        // Placed on the photo and selected, but on the list — the user positions and
        // sizes it on the photo straight away rather than in a panel.
        showsOverlayDetail = false
        selectedTool = .markup
        scheduleRender()
    }

    /// Selecting and deselecting both re-render: the baked overlays and the live
    /// proxy trade places on the selection, so the photo underneath has to change
    /// with it. Selecting does *not* open the detail panel — that is
    /// `openOverlayDetail(_:)` — so a tap on the photo picks a layer up for moving
    /// and resizing while the list stays on screen.
    /// Phone panel: a tap on empty photo hides the selected layer's box but keeps
    /// the layer in the panel (FS-05.03 §4) — the panel does not jump. Any new
    /// selection shows the box again.
    var isOverlayBoxHidden = false

    func selectOverlay(_ id: UUID?) {
        if id != nil { isOverlayBoxHidden = false }
        guard selectedOverlayID != id else { return }
        selectedOverlayID = id
        if id == nil { showsOverlayDetail = false }
        scheduleRender()
    }

    /// Selects a layer and opens its detail panel (content, font, sliders).
    func openOverlayDetail(_ id: UUID) {
        isOverlayBoxHidden = false
        selectedOverlayID = id
        showsOverlayDetail = true
        scheduleRender()
    }

    /// Leaves the detail panel but keeps the layer selected, so its box and gestures
    /// stay live on the photo back at the list.
    func closeOverlayDetail() {
        showsOverlayDetail = false
    }

    /// Opens one undo step for a whole drag, pinch or slider sweep.
    ///
    /// Deliberately *not* `beginContinuousChange()`, which also kicks an
    /// interactive render. Nothing about the photo changes when a caption moves,
    /// so a render per frame buys nothing and costs the drag its frame rate.
    func beginOverlayGesture() {
        guard !isOverlayGesture else { return }
        recordHistory()
        isOverlayGesture = true
        isAdjusting = true
    }

    func endOverlayGesture() {
        isOverlayGesture = false
        isAdjusting = isContinuousChange
    }

    func updateSelectedOverlay(_ update: (inout PhotoOverlay) -> Void) {
        guard let index = selectedOverlayIndex else { return }
        if !isOverlayGesture, !isContinuousChange { recordHistory() }
        update(&recipe.overlays[index])
        // While a layer is selected the preview is rendered *without* overlays and
        // the stage draws them live, so the baked image is already correct — it is
        // the photo, and the photo did not change. Re-rendering here is what made
        // dragging a caption flicker: every frame swapped the preview between the
        // interactive and the settled resolution.
        guard !isEditingOverlay else { return }
        scheduleRender()
    }

    func duplicateSelectedOverlay() {
        guard let index = selectedOverlayIndex else { return }
        recordHistory()
        var copy = recipe.overlays[index]
        copy.id = UUID()
        // Offset so the copy is visibly its own layer rather than hiding exactly
        // behind the original.
        copy.center = NormalizedPoint(
            x: min(1, copy.center.x + 0.04),
            y: min(1, copy.center.y + 0.04)
        )
        recipe.overlays.insert(copy, at: index + 1)
        selectedOverlayID = copy.id
        scheduleRender()
    }

    func deleteSelectedOverlay() {
        guard let index = selectedOverlayIndex else { return }
        recordHistory()
        recipe.overlays.remove(at: index)
        selectedOverlayID = nil
        scheduleRender()
    }

    func toggleSelectedOverlayVisibility() {
        updateSelectedOverlay { $0.isVisible.toggle() }
    }

    func renameSelectedOverlay(_ name: String) {
        guard let index = selectedOverlayIndex else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        recordHistory()
        recipe.overlays[index].name = trimmed
        scheduleRender()
    }

    /// A layer's name in the panel: what the user renamed it to, else its content
    /// — a text layer by what it says, resolved ("{camera}" tells nobody which
    /// caption it is), the rest by kind.
    func displayName(of overlay: PhotoOverlay) -> String {
        if !overlay.name.isEmpty { return overlay.name }
        switch overlay.kind {
        case .text:
            let resolved = resolvedText(for: overlay)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            return resolved.isEmpty ? "Empty text" : resolved
        case .image: return "Image"
        case .shape: return overlay.shapeStyle.displayName
        case .magnifier: return "Magnifier"
        case .drawing: return "Drawing"
        }
    }

    /// Layers are drawn back to front, so "forward" is later in the array.
    func moveSelectedOverlayForward() {
        guard let index = selectedOverlayIndex, index < recipe.overlays.count - 1 else { return }
        recordHistory()
        recipe.overlays.swapAt(index, index + 1)
        scheduleRender()
    }

    func moveSelectedOverlayBackward() {
        guard let index = selectedOverlayIndex, index > 0 else { return }
        recordHistory()
        recipe.overlays.swapAt(index, index - 1)
        scheduleRender()
    }

    // MARK: Layer-row actions, targeted by id so they never open a layer's detail.

    private func overlayIndex(id: UUID) -> Int? {
        recipe.overlays.firstIndex { $0.id == id }
    }

    func deleteOverlay(id: UUID) {
        guard let index = overlayIndex(id: id) else { return }
        recordHistory()
        recipe.overlays.remove(at: index)
        if selectedOverlayID == id { selectedOverlayID = nil }
        scheduleRender()
    }

    func toggleOverlayVisibility(id: UUID) {
        guard let index = overlayIndex(id: id) else { return }
        recordHistory()
        recipe.overlays[index].isVisible.toggle()
        scheduleRender()
    }

    /// Layers are drawn back to front, so "forward" is later in the array.
    func moveOverlay(id: UUID, forward: Bool) {
        guard let index = overlayIndex(id: id) else { return }
        let target = forward ? index + 1 : index - 1
        guard recipe.overlays.indices.contains(target) else { return }
        recordHistory()
        recipe.overlays.swapAt(index, target)
        scheduleRender()
    }

    func canMoveOverlay(id: UUID, forward: Bool) -> Bool {
        guard let index = overlayIndex(id: id) else { return false }
        return forward ? index < recipe.overlays.count - 1 : index > 0
    }

    /// Drag-to-reorder from the layer list. The list shows the overlays front-to-back
    /// (`reversed()`), so the offsets arrive in that display order and are mapped
    /// back onto the stored back-to-front array.
    func moveOverlays(fromDisplay source: IndexSet, toDisplay destination: Int) {
        var displayed = Array(recipe.overlays.reversed())
        guard !displayed.isEmpty else { return }
        displayed.move(fromOffsets: source, toOffset: destination)
        recordHistory()
        recipe.overlays = Array(displayed.reversed())
        scheduleRender()
    }

    /// Nudges the selected layer by a normalized delta. Clamped to the frame: a
    /// layer dragged off the photo would be unreachable afterwards.
    func moveSelectedOverlay(dx: Double, dy: Double) {
        updateSelectedOverlay { overlay in
            overlay.center = NormalizedPoint(
                x: min(1, max(0, overlay.center.x + dx)),
                y: min(1, max(0, overlay.center.y + dy))
            )
        }
    }

    /// Sets the selected layer's centre absolutely — the on-photo drag positions
    /// from a fixed start rather than accumulating per-frame deltas.
    func moveSelectedOverlay(toCenter center: NormalizedPoint) {
        updateSelectedOverlay { overlay in
            overlay.center = NormalizedPoint(
                x: min(1, max(0, center.x)),
                y: min(1, max(0, center.y))
            )
        }
    }

    /// Stamps a saved signature onto this photo. Appended rather than replacing, so
    /// applying a signature never silently discards a caption already in place.
    /// Fresh ids: the same signature can be applied twice, and undo has to be able
    /// to tell the two apart. Each layer remembers the preset, so an export with
    /// that preset as its watermark does not stamp it a second time (FS-05.04 §5).
    func applySignature(_ preset: SignaturePreset) {
        guard !preset.layers.isEmpty else { return }
        recordHistory()
        let stamped = preset.layers.map { layer in
            var copy = layer
            copy.id = UUID()
            copy.signaturePresetID = preset.id
            return copy
        }
        recipe.overlays.append(contentsOf: stamped)
        selectedOverlayID = stamped.last?.id
        showsOverlayDetail = false
        selectedTool = .markup
        scheduleRender()
    }

    // MARK: - Drawing (Markup)

    /// Whether the freehand drawing sub-mode is up. A modal takeover of the Markup
    /// tab, on the same pattern as Crop: the tab bar and panel step aside, the
    /// `PKCanvasView` and its tool picker own the photo, and Clear / Done are the
    /// only ways out.
    var isEditingDrawing = false

    var hasDrawing: Bool { recipe.overlays.contains { $0.kind == .drawing } }

    /// The drawing layer the canvas is working on — the selected layer when it is a
    /// drawing. Nil means the next strokes start a new layer.
    private(set) var editingDrawingLayerID: UUID?

    /// The strokes the canvas should open with — the layer being drawn on, so
    /// drawing again continues that layer rather than starting a blank one.
    var drawingData: Data? {
        guard let editingDrawingLayerID else { return nil }
        return recipe.overlays.first { $0.id == editingDrawingLayerID }?.drawing?.data
    }

    /// Enters drawing on the selected drawing layer, or on a new one when the
    /// selection is not a drawing. No history step: nothing changes until strokes
    /// are committed.
    func beginDrawing() {
        if let selected = selectedOverlay, selected.kind == .drawing {
            editingDrawingLayerID = selected.id
        } else {
            editingDrawingLayerID = nil
            selectOverlay(nil)
        }
        selectedTool = .markup
        isEditingDrawing = true
    }

    /// Writes the canvas into its drawing layer — creating the layer on the first
    /// strokes. `data` is `PKDrawing.dataRepresentation()` and `canvasSize` the
    /// points the canvas used, so the renderer can scale the vector to any
    /// resolution. One history step per commit.
    func commitDrawing(data: Data, canvasSize: CGSize, endsSession: Bool = true) {
        if endsSession { isEditingDrawing = false }
        let next = PhotoDrawing(
            data: data,
            canvasWidth: Double(canvasSize.width),
            canvasHeight: Double(canvasSize.height)
        )
        let stored: PhotoDrawing? = next.isEmpty ? nil : next
        if let id = editingDrawingLayerID,
           let index = recipe.overlays.firstIndex(where: { $0.id == id }) {
            // The canvas reports a change when it is *given* a drawing too (an
            // undo reloading it); that is not a new step, and recording one would
            // throw away the redo it just made possible.
            guard recipe.overlays[index].drawing?.data != stored?.data else { return }
            recordHistory()
            recipe.overlays[index].drawing = stored
        } else {
            guard !next.isEmpty else { return }
            recordHistory()
            let layer = PhotoOverlay.drawing(next)
            recipe.overlays.append(layer)
            editingDrawingLayerID = layer.id
            selectedOverlayID = layer.id
        }
        scheduleRender()
    }

    /// Pen / Marker in the phone's "Add a layer": a new, empty drawing layer at the
    /// top, selected, so its rows show and the first stroke lands in it. No
    /// history step until that stroke.
    func addDrawingLayer() {
        let layer = PhotoOverlay.drawing(nil)
        recipe.overlays.append(layer)
        selectedOverlayID = layer.id
        showsOverlayDetail = true
        selectedTool = .markup
    }

    /// Leaves drawing (the phone panel moved to another layer or tab). A drawing
    /// layer that never got a stroke is dropped — it would be an invisible layer
    /// nobody made on purpose.
    func endDrawing() {
        isEditingDrawing = false
        editingDrawingLayerID = nil
        let emptyIDs = recipe.overlays
            .filter { $0.kind == .drawing && $0.drawing == nil }
            .map(\.id)
        guard !emptyIDs.isEmpty else { return }
        recipe.overlays.removeAll { emptyIDs.contains($0.id) }
        if let selectedOverlayID, emptyIDs.contains(selectedOverlayID) {
            self.selectedOverlayID = recipe.overlays.last?.id
        }
        scheduleRender()
    }

    /// Clears the strokes of the layer being drawn on. The layer stays (empty), so
    /// the next strokes land in the same place in the stack.
    func clearDrawing() {
        guard let id = editingDrawingLayerID ?? selectedOverlay.flatMap({ $0.kind == .drawing ? $0.id : nil }),
              let index = recipe.overlays.firstIndex(where: { $0.id == id }),
              recipe.overlays[index].drawing != nil
        else { return }
        recordHistory()
        recipe.overlays[index].drawing = nil
        scheduleRender()
    }

    private var selectedOverlayIndex: Int? {
        guard let selectedOverlayID else { return nil }
        return recipe.overlays.firstIndex { $0.id == selectedOverlayID }
    }

    // MARK: Masks

    /// A mask from the New Mask sheet. Background is Subject turned inside out,
    /// named for what the user asked for.
    func addMask(option: EditorNewMaskOption) {
        addMask(kind: option.componentKind)
        guard let index = recipe.masks.indices.last else { return }
        guard option.startsInverted else { return }
        recipe.masks[index].isInverted = true
        scheduleRender()
    }

    /// Add / Subtract / Intersect area (FS-03.15d §1): a new area of `kind`
    /// in the selected mask, combined by `operation` after the areas already
    /// there. One undo step. The first area of a mask is always Add, so with
    /// no mask selected this makes a new mask.
    /// An area from the chooser grid (FS-03.13c §2): any kind, Background as
    /// Subject inverted, People as who and which part.
    func addMaskArea(
        option: EditorNewMaskOption,
        operation: MaskBlendOperation,
        person: Int? = nil,
        part: PhotoPersonPart? = nil
    ) {
        addMaskArea(kind: option.componentKind, operation: operation)
        guard let maskIndex = selectedMaskIndex,
              let componentIndex = recipe.masks[maskIndex].components.indices.last
        else { return }
        recipe.masks[maskIndex].components[componentIndex].isInverted = option.startsInverted
        if option == .people {
            recipe.masks[maskIndex].components[componentIndex].personIndex = person
            recipe.masks[maskIndex].components[componentIndex].personPart = part == .entire ? nil : part
        }
        scheduleRender()
    }

    func addMaskArea(kind: PhotoMaskComponentKind, operation: MaskBlendOperation) {
        guard let maskID = selectedMaskID, let index = recipe.masks.firstIndex(where: { $0.id == maskID }) else {
            addMask(kind: kind)
            return
        }
        recordHistory()
        var component = PhotoMaskComponent(kind: kind)
        component.operation = operation
        if kind == .subject || kind == .sky || kind == .people || kind.isFacePart {
            detectingMaskComponentIDs.insert(component.id)
        }
        recipe.masks[index].components.append(component)
        selectedComponentID = component.id
        markAwaitingPlacement(component)
        revealMaskShape()
    }

    func addMask(kind: PhotoMaskComponentKind) {
        recordHistory()
        let component = PhotoMaskComponent(kind: kind)
        if kind == .subject || kind == .sky || kind == .people || kind.isFacePart {
            detectingMaskComponentIDs.insert(component.id)
        }
        // "Mask n" whatever it holds (FS-03.13c §2, E4): a name taken from
        // the first area is wrong the moment a second is added. The kinds are
        // read from `MaskAreaSummary`.
        let number = recipe.masks.count + 1
        let mask = PhotoMask(name: "Mask \(number)", component: component)
        recipe.masks.append(mask)
        selectedMaskID = mask.id
        selectedComponentID = component.id
        selectedTool = .masks
        markAwaitingPlacement(component)
        revealMaskShape()
    }

    /// True while the selected gradient is still waiting for its first placement
    /// drag. The stage reads this to pick between place and move.
    var selectedComponentAwaitsPlacement: Bool {
        guard let component = selectedComponent else { return false }
        return unplacedComponentIDs.contains(component.id)
    }

    private func markAwaitingPlacement(_ component: PhotoMaskComponent) {
        guard component.kind == .linearGradient || component.kind == .radialGradient
        else { return }
        unplacedComponentIDs.insert(component.id)
    }

    /// Shifts every anchor of the selected component by a normalized delta — the
    /// whole-shape move behind "drag anywhere on the photo". Both gradient ends
    /// clamp independently, same as the guide knobs.
    func moveSelectedComponent(dx: Double, dy: Double) {
        func shifted(_ point: NormalizedPoint) -> NormalizedPoint {
            NormalizedPoint(
                x: min(1, max(0, point.x + dx)),
                y: min(1, max(0, point.y + dy))
            )
        }
        switch selectedComponent?.kind {
        case .linearGradient:
            updateSelectedComponent {
                $0.startPoint = shifted($0.startPoint)
                $0.endPoint = shifted($0.endPoint)
            }
        case .radialGradient:
            updateSelectedComponent {
                $0.center = shifted($0.center)
            }
        default:
            break
        }
    }

    func selectMask(_ id: UUID) {
        selectedMaskID = id
        selectedComponentID = recipe.masks.first(where: { $0.id == id })?.components.first?.id
        revealMaskShape()
        scheduleRender()
    }

    func selectComponent(_ id: UUID) {
        selectedComponentID = id
    }

    func renameSelectedMask(_ name: String) {
        guard let index = selectedMaskIndex else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recordHistory()
        recipe.masks[index].name = trimmed
    }

    func duplicateSelectedMask() {
        guard let index = selectedMaskIndex else { return }
        recordHistory()
        var copy = recipe.masks[index]
        copy.id = UUID()
        copy.name += " Copy"
        copy.components = copy.components.map {
            var component = $0
            component.id = UUID()
            return component
        }
        recipe.masks.insert(copy, at: index + 1)
        selectedMaskID = copy.id
        selectedComponentID = copy.components.first?.id
        scheduleRender()
    }

    func invertSelectedMask() {
        guard let index = selectedMaskIndex else { return }
        recordHistory()
        recipe.masks[index].isInverted.toggle()
        revealMaskShape()
        scheduleRender()
    }

    /// Ticking the effect back on re-reveals the red overlay — the user is about
    /// to judge the area again. Unticking hides it on the spot: leaving the tint
    /// up made "did the untick work?" unanswerable, and it was also the source
    /// of the reverse confusion — an eye switched on later while the guard
    /// against effect-off masks quietly refused to draw anything.
    func toggleSelectedMaskVisibility() {
        guard let id = selectedMaskID else { return }
        toggleMaskVisibility(id)
    }

    /// Hide / Show one mask's effect — the list's 👁, for any row.
    func toggleMaskVisibility(_ id: UUID) {
        guard let index = recipe.masks.firstIndex(where: { $0.id == id }) else { return }
        recordHistory()
        recipe.masks[index].isVisible.toggle()
        if id == selectedMaskID {
            if recipe.masks[index].isVisible {
                revealMaskShape()
            } else {
                maskOverlayFadeTask?.cancel()
                isMaskOverlayAutomatic = false
            }
        }
        scheduleRender()
    }

    func deleteSelectedMask() {
        guard let index = selectedMaskIndex else { return }
        recordHistory()
        recipe.masks.remove(at: index)
        selectedMaskID = recipe.masks.indices.contains(index)
            ? recipe.masks[index].id
            : recipe.masks.last?.id
        selectedComponentID = selectedMask?.components.first?.id
        scheduleRender()
    }

    func deleteSelectedComponent() {
        guard let maskIndex = selectedMaskIndex,
              let componentIndex = selectedComponentIndex
        else { return }
        recordHistory()
        recipe.masks[maskIndex].components.remove(at: componentIndex)
        if recipe.masks[maskIndex].components.isEmpty {
            recipe.masks.remove(at: maskIndex)
            selectedMaskID = recipe.masks.last?.id
        }
        selectedComponentID = selectedMask?.components.first?.id
        scheduleRender()
    }

    func updateSelectedComponent(_ update: (inout PhotoMaskComponent) -> Void) {
        guard let maskIndex = selectedMaskIndex,
              let componentIndex = selectedComponentIndex
        else { return }
        if !isContinuousChange { recordHistory() }
        update(&recipe.masks[maskIndex].components[componentIndex])
        // Any shape edit counts as placement: once the user has touched a knob or
        // placed a drag, the next photo drag must move, never rebuild.
        unplacedComponentIDs.remove(recipe.masks[maskIndex].components[componentIndex].id)
        revealMaskShape()
        scheduleRender()
    }

    /// `zoomScale` is what the photo is pinched to. The Size slider is a screen
    /// size, so the stroke records a proportionally smaller image-relative one —
    /// that is what lets a zoomed-in brush reach detail it could not otherwise.
    func beginBrushStroke(at point: NormalizedPoint, pressure: Double? = nil, zoomScale: CGFloat = 1) {
        guard selectedComponent?.kind == .brush,
              let maskIndex = selectedMaskIndex,
              let componentIndex = selectedComponentIndex
        else { return }
        beginContinuousChange()
        beginMaskShaping()
        let stroke = BrushStroke(
            points: [point],
            size: EditorLayoutMetrics.paintedSize(brushSize, zoomScale: zoomScale),
            feather: brushFeather,
            flow: brushFlow,
            isEraser: brushIsEraser,
            // Only a Pencil reports a force worth having. A stroke that
            // starts without one stays without one for its whole length —
            // the rasterizer draws a pressureless stroke at nominal width.
            pressures: pressure.map { [$0] } ?? []
        )
        recipe.masks[maskIndex].components[componentIndex].brushStrokes.append(stroke)
        activeBrushStrokeIndex =
            recipe.masks[maskIndex].components[componentIndex].brushStrokes.count - 1
        scheduleRender(delay: .milliseconds(30))
    }

    func continueBrushStroke(at point: NormalizedPoint, pressure: Double? = nil) {
        guard let maskIndex = selectedMaskIndex,
              let componentIndex = selectedComponentIndex,
              let activeBrushStrokeIndex,
              recipe.masks[maskIndex].components[componentIndex].brushStrokes.indices
                .contains(activeBrushStrokeIndex)
        else { return }
        var stroke = recipe.masks[maskIndex].components[componentIndex]
            .brushStrokes[activeBrushStrokeIndex]
        if let last = stroke.points.last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            guard distance > 0.002 else { return }
        }
        stroke.points.append(point)
        // Keep the two arrays the same length or drop pressure for the whole
        // stroke: a half-filled `pressures` would make the rasterizer's
        // segment weights line up with the wrong points.
        if !stroke.pressures.isEmpty {
            if let pressure {
                stroke.pressures.append(pressure)
            } else {
                stroke.pressures = []
            }
        }
        recipe.masks[maskIndex].components[componentIndex]
            .brushStrokes[activeBrushStrokeIndex] = stroke
        scheduleRender(delay: .milliseconds(40))
    }

    func endBrushStroke() {
        activeBrushStrokeIndex = nil
        endContinuousChange()
        endMaskShaping()
        scheduleRender()
    }

    /// The touch turned out to be a pinch: a second finger landed, so the stroke
    /// it opened is thrown away along with the history entry it recorded. Without
    /// this, every zoom inside the mask brush left a dab of paint behind and cost
    /// an undo to clear.
    func cancelBrushStroke() {
        defer {
            activeBrushStrokeIndex = nil
            isContinuousChange = false
            isAdjusting = isOverlayGesture
            endMaskShaping()
        }
        guard let maskIndex = selectedMaskIndex,
              let componentIndex = selectedComponentIndex,
              let activeBrushStrokeIndex,
              recipe.masks[maskIndex].components[componentIndex].brushStrokes.indices
                .contains(activeBrushStrokeIndex)
        else { return }
        recipe.masks[maskIndex].components[componentIndex]
            .brushStrokes.remove(at: activeBrushStrokeIndex)
        history.discardLast(matching: recipe)
        scheduleRender()
    }

    func setAutomaticMaskPoint(_ point: NormalizedPoint) {
        // Subject takes every subject; a tap picks for Object and Color Range.
        guard let component = selectedComponent,
              component.kind == .object || component.kind == .colorRange
        else { return }
        if component.kind == .object {
            detectingMaskComponentIDs.insert(component.id)
            updateSelectedComponent { $0.objectPoint = point }
        } else if let color = samplePreviewColor(at: point) {
            updateSelectedComponent {
                $0.sampledRed = color.red
                $0.sampledGreen = color.green
                $0.sampledBlue = color.blue
            }
        }
    }

    func setGradient(start: NormalizedPoint, end: NormalizedPoint) {
        guard let component = selectedComponent else { return }
        switch component.kind {
        case .linearGradient:
            updateSelectedComponent {
                $0.startPoint = start
                $0.endPoint = end
            }
        case .radialGradient:
            let dx = end.x - start.x
            let dy = end.y - start.y
            updateSelectedComponent {
                $0.center = start
                $0.radiusX = min(1, max(0.02, abs(dx)))
                $0.radiusY = min(1, max(0.02, abs(dy)))
            }
        default:
            break
        }
    }

    // MARK: Render/save

    func scheduleRender(delay: Duration = .milliseconds(90)) {
        if isContinuousChange {
            scheduleInteractiveRender()
            return
        }

        cancelInteractiveRender()
        renderTask?.cancel()
        renderGeneration += 1
        let generation = renderGeneration
        renderTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            await self.renderPreview(
                generation: generation,
                maximumDimension: self.settleDimension
            )
        }
    }

    func renderNow() async {
        renderTask?.cancel()
        cancelInteractiveRender()
        renderGeneration += 1
        await renderPreview(
            generation: renderGeneration,
            maximumDimension: settleDimension
        )
    }

    func saveCopy(format: PhotoOutputFormat, metadata: MetadataLevel) async {
        guard let session, let loadedSource else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let result = try await service.saveCopy(
                session: session,
                source: loadedSource,
                recipe: recipe,
                renderRecipe: renderReady(recipe),
                requestedFormat: format,
                metadata: metadata,
                album: sourceAlbum
            )
            didFallbackToJPEG = result.fellBackToJPEG
            savedAssetID = result.assetID
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Save as Copy for a file photo (FS-18 03 §5): `‹name› (edited).jpg`
    /// beside the original. Returns the new file's name, nil on failure
    /// (the error is in `errorMessage`).
    func saveFileCopy(of original: URL, format: PhotoOutputFormat = .preserve) async -> String? {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            return try await EditedCopyWriter().write(renderReady(recipe), of: original, format: format).lastPathComponent
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func saveChanges(format: PhotoOutputFormat) async {
        guard let session, let loadedSource else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let result = try await service.saveChanges(
                session: session,
                source: loadedSource,
                recipe: recipe,
                renderRecipe: renderReady(recipe),
                requestedFormat: format
            )
            didFallbackToJPEG = result.fellBackToJPEG
            savedAssetID = result.assetID
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A failure from outside the controller — a file copy's autosave —
    /// in the same alert.
    func showError(_ message: String) {
        errorMessage = message
    }

    func clearError() {
        errorMessage = nil
    }

    func clearLoadFailure() {
        loadFailure = nil
    }

    /// The Source menu's switch: a file that won't open says why and leaves
    /// the editor on the one it had (FS-03.04b §3) — never swallowed.
    func switchSource(_ option: PhotoEditSourceOption) async {
        do {
            try await selectSource(option)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A photo the index already knows can't be opened — a RAW this iOS
    /// build can't read (FS-03.04b): said at once, nothing requested.
    func failWithoutLoading(_ failure: EditorLoadFailure) {
        isLoading = false
        loadFailure = failure
    }

    private func scheduleInteractiveRender() {
        renderTask?.cancel()
        renderTask = nil
        interactiveRenderPending = true
        guard interactiveRenderTask == nil else { return }

        renderGeneration += 1
        let generation = renderGeneration
        interactiveRenderTask = Task { [weak self] in
            guard let self else { return }
            await self.runInteractiveRenderLoop(generation: generation)
        }
    }

    private func runInteractiveRenderLoop(generation: Int) async {
        while !Task.isCancelled, generation == renderGeneration {
            guard interactiveRenderPending else { break }
            interactiveRenderPending = false
            let isInteractive = isContinuousChange
            let changesRAWDemosaic = isInteractive
                && isRAWSource
                && selectedAdjustment.affectsRAWDemosaic
            let maximumDimension: CGFloat
            if isInteractive {
                maximumDimension = interactiveEdge(changesRAWDemosaic: changesRAWDemosaic)
            } else {
                maximumDimension = settleDimension
                frozenInteractiveEdge = nil
            }
            await renderPreview(
                generation: generation,
                maximumDimension: maximumDimension,
                usesInteractiveBase: isInteractive
            )
            await Task.yield()
        }

        guard generation == renderGeneration else { return }
        interactiveRenderTask = nil
        if interactiveRenderPending {
            scheduleInteractiveRender()
        }
    }

    private func updatePreviewAspect(from size: CGSize, recipe: PhotoEditRecipe) {
        guard size.width > 0, size.height > 0 else { return }
        let crop = recipe.crop
        let signature = [
            recipe.sourceFilename ?? "",
            "\(crop.rect.x),\(crop.rect.y),\(crop.rect.width),\(crop.rect.height)",
            "\(crop.straightenDegrees),\(crop.quarterTurns),\(crop.flippedHorizontally)"
        ].joined(separator: "|")
        guard signature != previewAspectSignature else { return }
        previewAspectSignature = signature
        previewAspectRatio = size.width / size.height
    }

    // MARK: - Interactive resolution

    /// Longest edge, in pixels, of the preview rendered while a finger is still
    /// moving: **always the size the photo is actually displayed at**, pushed in by
    /// the stage as `displayEdge`.
    ///
    /// It used to be a flat 1024, which is below the display on any modern phone, so
    /// every slider drag visibly softened the picture and it snapped back sharp on
    /// release. Dropping resolution is not an option here — the whole point of a
    /// live preview is judging the photo — so smoothness comes from *rate* instead:
    /// the render loop coalesces, keeping only the latest recipe, so a heavy recipe
    /// draws fewer frames per second rather than a smaller picture.
    private func interactiveEdge(changesRAWDemosaic: Bool) -> CGFloat {
        // Re-demosaicing a RAW per frame is in another cost class entirely; that
        // path keeps its own draft ceiling.
        guard !changesRAWDemosaic else { return Self.rawDemosaicEdge }
        // Frozen for the whole gesture anyway: if the stage were to resize mid-drag,
        // re-rendering at a new pixel size would resample the photo differently and
        // — at 800% zoom especially — read as the picture twitching.
        if let frozenInteractiveEdge { return frozenInteractiveEdge }
        // A zoomed stage can ask for more than the settle size; a *drag* still
        // stops there, because paying for 4800px per frame would cost the frame
        // rate the interactive render exists to protect.
        // Half the displayed size while the finger moves, like Lightroom's
        // tracking proxy (FS-03.18 §1); the settle render on release is full
        // size. One constant, so the trade can be tuned on a device.
        let edge = min(Self.settleEdge, max(Self.minimumDraftEdge, (displayEdge * Self.interactiveScale).rounded()))
        frozenInteractiveEdge = edge
        return edge
    }

    /// Size the render that stays on screen aims for: the settle size normally, and
    /// the display size when the photo is pinched open past it.
    ///
    /// Past the settle size it goes up in 400px steps, so a pinch lands on a
    /// few sizes and the renderer's kept original (FS-03.18 AC-5, keyed by
    /// size) is not decoded again for every pixel of zoom.
    var settleDimension: CGFloat {
        guard displayEdge > Self.settleEdge else { return Self.settleEdge }
        return min(Self.zoomedSettleEdge, (displayEdge / Self.settleStep).rounded(.up) * Self.settleStep)
    }
    private static let settleStep: CGFloat = 400

    /// Called by the stage: how large the photo is actually drawn, in pixels, zoom
    /// included. This is what a render targets — never less.
    func setDisplaySize(_ size: CGSize, scale: CGFloat) {
        let edge = max(size.width, size.height) * max(1, scale)
        guard edge > 0 else { return }
        let clamped = min(
            Self.zoomedSettleEdge,
            max(Self.minimumInteractiveEdge, edge.rounded())
        )
        guard abs(clamped - displayEdge) >= 1 else { return }
        displayEdge = clamped
    }

    private func cancelInteractiveRender() {
        interactiveRenderTask?.cancel()
        interactiveRenderTask = nil
        interactiveRenderPending = false
    }

    private func renderPreview(
        generation: Int,
        maximumDimension: CGFloat = settleEdge,
        usesInteractiveBase: Bool = false
    ) async {
        guard let loadedSource else { return }
        if !isRendering { isRendering = true }
        let renderedRecipe = recipe
        do {
            var previewRecipe = recipe
            if selectedTool == .crop {
                // Crop handles operate in the uncropped source coordinate
                // space. Local masks are hidden only while framing so their
                // post-crop normalized coordinates are not drawn in the wrong
                // coordinate system.
                previewRecipe.crop.rect = .full
                previewRecipe.crop.aspect = .free
                previewRecipe.masks = []
                // Overlays and the drawing are normalized against the cropped frame
                // too, and would only be in the way over the framing grid.
                previewRecipe.overlays = []
            }
            // A selected layer is drawn live by the stage instead, so the bake
            // steps aside — otherwise the caption appears twice while it is being
            // moved, once where it was and once where it is going.
            //
            // Loupes other than the selected one stay baked: they show the photo
            // underneath, and the stage's proxy draws on a transparent canvas
            // with no pixels to magnify, so dropping them would blank them for
            // the whole time any layer is selected. The selected one does step
            // aside, like every other layer, or its ring would appear twice
            // while it is being dragged — once where the bake last had it and
            // once under the finger.
            if isEditingOverlay {
                let selected = selectedOverlayID
                previewRecipe.overlays = previewRecipe.overlays.filter {
                    // Drawing layers have no live proxy, so they stay baked too.
                    ($0.kind == .magnifier && $0.id != selected) || $0.kind == .drawing
                }
            }
            // The canvas draws its own strokes live while a drawing is being made,
            // so the baked drawing steps aside to avoid a doubled image.
            if isEditingDrawing, let editingDrawingLayerID {
                previewRecipe.overlays.removeAll { $0.id == editingDrawingLayerID }
            }
            previewRecipe = renderReady(previewRecipe)
            // While a finger moves: the draft — sharpening, noise reduction
            // and grain step aside unless they are what is being dragged; the
            // settle render on release puts them back (FS-03.18 §1).
            if usesInteractiveBase {
                previewRecipe = previewRecipe.interactiveDraft(editing: selectedAdjustment)
            }
            // Only inside the single-mask editor: the list level is for choosing
            // a mask, and `selectMask` flips `showsMaskOverlay` on for the row
            // taps too — without the `editingMaskAdjustments` gate that tinted
            // the photo red while the user was still just browsing the list.
            let showsOverlay = showsMaskOverlay
                && selectedTool == .masks
                && editingMaskAdjustments
            // Recorded before the render is sent, so a close() while it is in
            // flight still releases what it keeps.
            if !usesInteractiveBase { keptOriginalURLs.insert(loadedSource.info.url) }
            let preview = if usesInteractiveBase {
                try await service.renderer.renderInteractivePreviewImages(
                    source: loadedSource.info,
                    recipe: previewRecipe,
                    maximumDimension: maximumDimension,
                    cachesBase: !(
                        isRAWSource && selectedAdjustment.affectsRAWDemosaic
                    ),
                    showsMaskOverlay: showsOverlay,
                    selectedMaskID: selectedMaskID
                )
            } else {
                try await service.renderer.renderPreviewImages(
                    source: loadedSource.info,
                    recipe: previewRecipe,
                    maximumDimension: maximumDimension,
                    showsMaskOverlay: showsOverlay,
                    selectedMaskID: selectedMaskID,
                    // The original stays decoded between settle renders
                    // (FS-03.18 AC-5); released in `close()`.
                    keepsDecodedOriginal: true
                )
            }
            guard generation == renderGeneration else { return }
            if usesInteractiveBase { renderCounts.draft += 1 } else { renderCounts.settle += 1 }
            let image = UIImage(cgImage: preview.displayImage)
            updatePreviewAspect(from: image.size, recipe: previewRecipe)
            editedPreviewImage = image
            if !usesInteractiveBase, !showsOverlay, selectedTool != .crop,
               !isEditingOverlay, !isEditingDrawing, maximumDimension <= Self.settleEdge {
                lastCleanSettle = (image, renderedRecipe)
            }
            if isVisualizingSpots { refreshSpotMap() }
            colorSamplingImage = preview.cleanImage
            scheduleHistogram(isDragging: usesInteractiveBase)
            if showsHighlightClipping || showsShadowClipping { refreshClippingOverlay() }
            await resolveMaskDetection()
            if !isContinuousChange {
                refreshMaskThumbnails()
                refreshFilterThumbnails()
            }
        } catch {
            guard generation == renderGeneration else { return }
            errorMessage = error.localizedDescription
        }
        // Stays on through a drag: flipping it per frame re-rendered every
        // view that reads it, every frame (FS-03.18 A4).
        if generation == renderGeneration, !isContinuousChange {
            isRendering = false
        }
    }

    /// Ends the "detecting" state of every shape whose automatic mask has now been
    /// computed, and says so when one came back empty — the mask stays, empty, so
    /// the user can Undo, delete it or paint instead.
    private func resolveMaskDetection() async {
        // A mask deleted mid-detection is never resolved by a render; drop its id
        // here so the set only ever holds components that still exist.
        guard !detectingMaskComponentIDs.isEmpty else { return }
        let live = Set(recipe.masks.flatMap(\.components).map(\.id))
        if !detectingMaskComponentIDs.isSubset(of: live) {
            detectingMaskComponentIDs.formIntersection(live)
            guard !detectingMaskComponentIDs.isEmpty else { return }
        }
        let resolved = await service.renderer.resolvedAutomaticMaskComponentIDs()
        let empty = await service.renderer.emptyAutomaticMaskComponentIDs()
        let finished = detectingMaskComponentIDs.intersection(resolved)
        guard !finished.isEmpty else { return }
        detectingMaskComponentIDs.subtract(finished)
        let failedKinds = recipe.masks
            .flatMap(\.components)
            .filter { finished.contains($0.id) && empty.contains($0.id) }
            .map(\.kind)
        if let kind = failedKinds.first {
            showMaskDetectionNotice(Self.detectionFailureText(for: kind))
        }
        // An Object tap on background selects nothing: the area goes back to
        // waiting for a tap, with no undo step of its own.
        for maskIndex in recipe.masks.indices {
            for componentIndex in recipe.masks[maskIndex].components.indices {
                let component = recipe.masks[maskIndex].components[componentIndex]
                if component.kind == .object, finished.contains(component.id), empty.contains(component.id) {
                    recipe.masks[maskIndex].components[componentIndex].objectPoint = nil
                }
            }
        }
    }

    static func detectionFailureText(for kind: PhotoMaskComponentKind) -> String {
        switch kind {
        case .sky: "Couldn't find the sky"
        case .object: "Nothing to select there"
        case .people: "Couldn't find a person"
        case .faceSkin, .eyes, .lips: "Couldn't find a face"
        default: "Couldn't find a subject"
        }
    }

    private func showMaskDetectionNotice(_ text: String) {
        maskDetectionNoticeTask?.cancel()
        maskDetectionNotice = text
        maskDetectionNoticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.maskDetectionNotice = nil
        }
    }

    /// The histogram always describes the whole photo — not the part of it that
    /// happens to be on screen, and not the selected mask either. Zooming in to
    /// check detail, or opening a mask, must not change what the card says about
    /// the exposure of the frame.
    private func updateHistogram() async {
        guard let colorSamplingImage else { return }
        renderCounts.histograms += 1
        histogram = await service.renderer.histogram(of: colorSamplingImage)
    }

    /// One histogram at a time, never awaited by the render loop, and at most
    /// five a second while a finger moves — Lightroom's
    /// `_startRenderingHistograms.ABORT there is current histogram task`
    /// (FS-03.18 §2). The settle frame always gets one.
    private func scheduleHistogram(isDragging: Bool) {
        let now = ContinuousClock.now
        if isDragging {
            if histogramTask != nil { return }
            if let last = lastHistogramAt, now - last < Self.draggingHistogramInterval { return }
        }
        histogramTask?.cancel()
        lastHistogramAt = now
        histogramTask = Task { [weak self] in
            await self?.updateHistogram()
            self?.histogramTask = nil
        }
    }

    // MARK: Clipping layers (FS-03.18 §4)

    var showsHighlightClipping = false {
        didSet { if oldValue != showsHighlightClipping { refreshClippingOverlay() } }
    }
    var showsShadowClipping = false {
        didSet { if oldValue != showsShadowClipping { refreshClippingOverlay() } }
    }
    /// Red / blue where the shown picture clips; nil while both are off.
    private(set) var clippingOverlay: UIImage?
    @ObservationIgnored private var clippingTask: Task<Void, Never>?

    /// Built off the main actor from the frame just drawn; a newer frame
    /// cancels the one in flight.
    private func refreshClippingOverlay() {
        clippingTask?.cancel()
        let highlights = showsHighlightClipping, shadows = showsShadowClipping
        guard highlights || shadows, let image = colorSamplingImage else {
            if clippingOverlay != nil { clippingOverlay = nil }
            return
        }
        let box = DecodeHopBox(image)
        clippingTask = Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) {
                ClippingOverlay.make(from: box.value, highlights: highlights, shadows: shadows).map(DecodeHopBox.init)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.clippingOverlay = made.map { UIImage(cgImage: $0.value) }
        }
    }

    @ObservationIgnored private var histogramTask: Task<Void, Never>?
    @ObservationIgnored private var lastHistogramAt: ContinuousClock.Instant?

    /// Frames drawn and histograms built since the editor opened — what
    /// FS-03.18 AC-3 and AC-4's tests count.
    struct RenderCounts: Equatable {
        var draft = 0
        var settle = 0
        var histograms = 0
    }
    @ObservationIgnored private(set) var renderCounts = RenderCounts()
    /// The files the renderer was asked to keep decoded (AC-5).
    @ObservationIgnored private var keptOriginalURLs: Set<URL> = []

    #if DEBUG
    /// Tests: a file to render without a PhotoKit session.
    func useSourceForTesting(_ info: PhotoRenderSourceInfo) {
        loadedSource = LoadedPhotoEditSource(optionID: "test", info: info)
    }
    #endif
    static let draggingHistogramInterval: Duration = .milliseconds(200)

    /// Mask rows show the real shape of their mask. Thumbnails are rebuilt only
    /// when the mask set or its geometry actually changed, never per slider frame.
    private func refreshMaskThumbnails() {
        guard let loadedSource else { return }
        guard !recipe.masks.isEmpty else {
            maskThumbnailSignature = ""
            maskThumbnails = [:]
            return
        }
        let signature = maskGeometrySignature(for: recipe)
        guard signature != maskThumbnailSignature else { return }
        maskThumbnailSignature = signature
        maskThumbnailTask?.cancel()
        let recipe = recipe
        let info = loadedSource.info
        maskThumbnailTask = Task { [weak self] in
            guard let self else { return }
            do {
                let resolved = try await service.renderer.maskThumbnails(
                    source: info,
                    recipe: recipe
                )
                guard !Task.isCancelled else { return }
                maskThumbnails = resolved.images.mapValues { UIImage(cgImage: $0) }
            } catch {
                // A missing thumbnail only costs the row its preview image.
            }
        }
    }

    /// Renders the swatches for the strip on screen, if they are not already there.
    /// Called when the Filters tab appears, when the strip changes, and after every
    /// settled render — a swatch has to show the photo as it is now, not as it was
    /// before the exposure moved.
    func refreshFilterThumbnails() {
        guard selectedTool == .filters, let loadedSource else { return }
        let signature = filterThumbnailBaseSignature(for: recipe)
        if signature != filterThumbnailSignature {
            filterThumbnailSignature = signature
            // Tone, colour or framing moved, so every swatch already rendered —
            // including the strips not on screen — describes an older photo.
            filterThumbnails = [:]
            lutThumbnails = [:]
        }
        // The Presets tab shows every look at once now, so all 49 need a swatch.
        // Rendered one category at a time inside the task: each batch is ≤24 looks
        // so the LUT cache is never blown, and the swatches stream in category by
        // category rather than all appearing after one long await.
        guard PhotoFilter.allCases.contains(where: { filterThumbnails[$0] == nil })
        else { return }
        filterThumbnailTask?.cancel()
        let recipe = recipe
        let info = loadedSource.info
        filterThumbnailTask = Task { [weak self] in
            guard let self else { return }
            for category in FilmLookCategory.allCases {
                let filters = PhotoFilter.all(in: category)
                    .filter { self.filterThumbnails[$0] == nil }
                guard !filters.isEmpty else { continue }
                do {
                    let resolved = try await service.renderer.filterThumbnails(
                        source: info,
                        recipe: recipe,
                        filters: filters
                    )
                    guard !Task.isCancelled, signature == filterThumbnailSignature else { return }
                    filterThumbnails.merge(
                        resolved.images.mapValues { UIImage(cgImage: $0) },
                        uniquingKeysWith: { _, rendered in rendered }
                    )
                } catch {
                    // Swatches are a nicety: the strip falls back to drawing each
                    // look as a two-tone gradient instead.
                }
            }
        }
    }

    /// Swatches for the imported LUTs on screen, missing ones only.
    func refreshLUTThumbnails(ids: [String]) {
        guard let loadedSource else { return }
        let signature = filterThumbnailBaseSignature(for: recipe)
        if signature != filterThumbnailSignature {
            filterThumbnailSignature = signature
            filterThumbnails = [:]
            lutThumbnails = [:]
        }
        let missing = ids.filter { lutThumbnails[$0] == nil }
        guard !missing.isEmpty else { return }
        lutThumbnailTask?.cancel()
        let recipe = recipe
        let info = loadedSource.info
        lutThumbnailTask = Task { [weak self] in
            guard let self else { return }
            guard let resolved = try? await service.renderer.lutThumbnails(
                source: info,
                recipe: recipe,
                lutIDs: missing
            ), !Task.isCancelled, signature == filterThumbnailSignature else { return }
            lutThumbnails.merge(
                resolved.images.mapValues { UIImage(cgImage: $0) },
                uniquingKeysWith: { _, rendered in rendered }
            )
        }
    }

    /// Everything *under* the filter — tone, the Color tab, framing, which file is
    /// being edited. Deliberately not the filter or its intensity: those are what
    /// the swatches are showing, and changing them must not rebuild them.
    private func filterThumbnailBaseSignature(for recipe: PhotoEditRecipe) -> String {
        [
            "\(recipe.source)",
            recipe.sourceFilename ?? "",
            "\(recipe.adjustments)",
            "\(recipe.color)",
            "\(recipe.crop)",
        ].joined(separator: "#")
    }

    private func maskGeometrySignature(for recipe: PhotoEditRecipe) -> String {
        var parts: [String] = ["\(recipe.crop)"]
        for mask in recipe.masks {
            parts.append("\(mask.id)|\(mask.isInverted)|\(mask.isVisible)")
            for component in mask.components {
                parts.append("\(component)")
            }
        }
        return parts.joined(separator: "#")
    }

    private func renderOriginal() async {
        guard let loadedSource else { return }
        var identity = PhotoEditRecipe.identity
        identity.source = recipe.source
        identity.sourceFilename = recipe.sourceFilename
        // A multi-photo run has usually drawn this already, in the preloader
        // or on an earlier visit: the same identity render at the same size.
        if let previewCache, let option = selectedSourceOption,
           let cached = await previewCache.originalPreview(
               assetID: origin.id,
               stamp: origin.stamp,
               optionID: option.id
           ),
           let cgImage = cached.cgImage {
            originalPreviewImage = cached
            isOriginalFromCache = true
            resolvePendingUpright()
            await service.renderer.installInteractiveBase(
                cgImage,
                source: loadedSource.info,
                recipe: identity
            )
            return
        }
        isOriginalFromCache = false
        do {
            let cgImage = try await service.renderer.renderPreview(
                source: loadedSource.info,
                recipe: identity,
                maximumDimension: Self.settleEdge
            )
            originalPreviewImage = UIImage(cgImage: cgImage)
            resolvePendingUpright()
            await service.renderer.installInteractiveBase(
                cgImage,
                source: loadedSource.info,
                recipe: identity
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func recordHistory() {
        guard !isContinuousChange else { return }
        history.record(recipe)
        adoptSessionLensChoice()
    }

    /// The first edit writes the lens source the RAW was resolved to when it
    /// opened (FS-03.16 §3, E19). Until then the choice lives in the session
    /// only, so a RAW opened and closed untouched stays an identity recipe —
    /// no edited dot, no save prompt. Undo of that first edit goes back to
    /// the recipe without it.
    private func adoptSessionLensChoice() {
        if recipe.lensProfile == nil, let sessionLensChoice {
            recipe.lensProfile = sessionLensChoice
        }
    }

    // MARK: External display (FS-26 §4 Editor row, row 28g)

    /// What the external screen follows: the edit, the framing Crop opened
    /// on, Before/After, a finger on a control, and whether the preview on
    /// the stage is the plain edit (`renderPreview`'s steps aside).
    var externalEditorState: ExternalEditorState {
        ExternalEditorState(
            recipe: recipe,
            cropBeforeSession: selectedTool == .crop ? (cropSession?.crop ?? recipe.crop) : nil,
            showsOriginal: showsOriginal,
            isAdjusting: isAdjusting,
            previewIsClean: ExternalEditProjection.previewIsClean(
                isCropping: selectedTool == .crop,
                showsMaskOverlay: showsMaskOverlay && selectedTool == .masks && editingMaskAdjustments,
                isEditingLayer: isEditingOverlay,
                isEditingDrawing: isEditingDrawing
            )
        )
    }

    /// A frame for the external screen, rendered by the editor's renderer:
    /// every layer baked (none is drawn live there), no mask overlay. A draft
    /// starts from the interactive base the editor already holds; the full
    /// frame decodes at the display's size and keeps nothing — the renderer's
    /// one kept original stays the editor's (FS-03.18 AC-5), never evicted by
    /// a second size.
    func renderExternalFrame(_ request: ExternalEditRequest) async throws -> CGImage {
        guard let loadedSource else { throw PhotoEditingError.unavailable }
        // Superseded before it reached the renderer: nothing to do.
        try Task.checkCancellation()
        let recipe = renderReady(request.recipe)
        // Lens Blur's draft reuses one prebuilt set of levels keyed by frame
        // size; the editor's draft is another size, so alternating the two
        // would rebuild all eight levels every frame for both.
        if request.isDraft, recipe.lensBlur.isIdentity {
            return try await service.renderer.renderInteractivePreviewImages(
                source: loadedSource.info,
                recipe: recipe.interactiveDraft(editing: selectedAdjustment),
                maximumDimension: request.maximumDimension,
                cachesBase: false
            ).displayImage
        }
        return try await service.renderer.renderPreview(
            source: loadedSource.info,
            recipe: request.isDraft ? recipe.interactiveDraft(editing: selectedAdjustment) : recipe,
            maximumDimension: request.maximumDimension
        )
    }

    /// The recipe as the renderer needs it: text layers carry expanded tokens
    /// rather than `{camera}` templates.
    ///
    /// Every render and every save goes through here. The stored recipe keeps the
    /// template — it is what gets written into the photo's adjustment data, and
    /// reopening the edit has to show the tokens the user typed, not the values
    /// they happened to expand to.
    private func renderReady(_ recipe: PhotoEditRecipe) -> PhotoEditRecipe {
        var recipe = recipe
        // The session's lens source renders before the first edit writes it.
        if recipe.lensProfile == nil, let sessionLensChoice {
            recipe.lensProfile = sessionLensChoice
        }
        guard recipe.overlays.contains(where: { $0.kind == .text }) else { return recipe }
        var resolved = recipe
        resolved.overlays = recipe.overlays.map { overlay in
            guard overlay.kind == .text else { return overlay }
            var copy = overlay
            copy.text = resolvedText(for: overlay)
            return copy
        }
        return resolved
    }

    private var selectedMaskIndex: Int? {
        guard let selectedMaskID else { return nil }
        return recipe.masks.firstIndex { $0.id == selectedMaskID }
    }

    private var selectedComponentIndex: Int? {
        guard let maskIndex = selectedMaskIndex, let selectedComponentID else { return nil }
        return recipe.masks[maskIndex].components.firstIndex { $0.id == selectedComponentID }
    }

    private func repairSelection() {
        if let selectedMaskID,
           !recipe.masks.contains(where: { $0.id == selectedMaskID }) {
            self.selectedMaskID = recipe.masks.first?.id
        }
        if let selectedComponentID,
           selectedMask?.components.contains(where: { $0.id == selectedComponentID }) != true {
            self.selectedComponentID = selectedMask?.components.first?.id
        }
        if let selectedPointColorID,
           !recipe.color.points.contains(where: { $0.id == selectedPointColorID }) {
            self.selectedPointColorID = recipe.color.points.last?.id
        }
        // Deselected rather than moved to a neighbour: undoing past a layer's
        // creation should leave the Text tab at its list, not silently editing a
        // different caption.
        if let selectedOverlayID,
           !recipe.overlays.contains(where: { $0.id == selectedOverlayID }) {
            self.selectedOverlayID = nil
        }
    }

    private func constrainedCropRect(_ rect: NormalizedRect) -> NormalizedRect {
        var width = min(1, max(0.05, rect.width))
        var height = min(1, max(0.05, rect.height))
        if let ratio = requestedCropRatio {
            let normalizedRatio = ratio / max(0.0001, cropSpaceAspect)
            if width / height > normalizedRatio {
                width = height * normalizedRatio
            } else {
                height = width / normalizedRatio
            }
        }
        let centerX = rect.x + rect.width / 2
        let centerY = rect.y + rect.height / 2
        return NormalizedRect(
            x: min(1 - width, max(0, centerX - width / 2)),
            y: min(1 - height, max(0, centerY - height / 2)),
            width: width,
            height: height
        )
    }

    /// Width over height of the space `crop.rect` is normalized in: the
    /// turned photo's bounding box (`PhotoRenderService.applyCrop`). Ratio
    /// locks measure against this, or a 1:1 at 10° came out 1.2:1.
    private var cropSpaceAspect: Double {
        RotatedCropFit.boundingAspect(imageAspect: effectiveImageAspect, degrees: recipe.crop.straightenDegrees)
    }

    /// The photo's own width over height after quarter turns — the shape the
    /// Transform stage turns and the crop sits inside.
    var cropImageAspect: Double { effectiveImageAspect }

    private var effectiveImageAspect: Double {
        let baseAspect: Double
        if let originalPreviewImage {
            baseAspect = Double(
                originalPreviewImage.size.width / max(1, originalPreviewImage.size.height)
            )
        } else if let info = loadedSource?.info {
            let encodedAspect = Double(max(1, info.pixelWidth))
                / Double(max(1, info.pixelHeight))
            switch info.orientation {
            case .left, .leftMirrored, .right, .rightMirrored:
                baseAspect = 1 / encodedAspect
            default:
                baseAspect = encodedAspect
            }
        } else {
            baseAspect = 1
        }
        return recipe.crop.quarterTurns.isMultiple(of: 2)
            ? baseAspect
            : 1 / baseAspect
    }

    private var requestedCropRatio: Double? {
        if let ratio = recipe.crop.aspect.ratio { return ratio }
        return recipe.crop.aspect == .original ? effectiveImageAspect : nil
    }

    /// The Markup colour eyedropper: the photo's own colour under the finger (the
    /// clean preview — no layer is sampled back into itself).
    func sampledOverlayColor(at point: NormalizedPoint) -> OverlayColor? {
        samplePreviewColor(at: point).map { OverlayColor(red: $0.red, green: $0.green, blue: $0.blue) }
    }

    private func samplePreviewColor(at point: NormalizedPoint)
        -> (red: Double, green: Double, blue: Double)? {
        guard let cgImage = colorSamplingImage else { return nil }
        let x = min(cgImage.width - 1, max(0, Int(point.x * Double(cgImage.width))))
        let y = min(cgImage.height - 1, max(0, Int(point.y * Double(cgImage.height))))
        guard let cropped = cgImage.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))
        else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        return pixel.withUnsafeMutableBytes { bytes in
            guard let baseAddress = bytes.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: 1,
                      height: 1,
                      bitsPerComponent: 8,
                      bytesPerRow: 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return nil }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let values = bytes.bindMemory(to: UInt8.self)
            return (
                Double(values[0]) / 255,
                Double(values[1]) / 255,
                Double(values[2]) / 255
            )
        }
    }
}

// MARK: - Tone curve

extension PhotoEditorController {
    /// The curve the curve editor is working on: the photo's, or — after a
    /// mask's Edit Curve — that mask's own (FS-03.15d §2). A mask curve that
    /// goes back to identity is dropped, so it writes no key.
    var editedCurve: ToneCurveAdjustments {
        get {
            if let id = curveTargetMaskID, let mask = recipe.masks.first(where: { $0.id == id }) {
                return mask.curve ?? .identity
            }
            return recipe.curve
        }
        set {
            if let id = curveTargetMaskID, let index = recipe.masks.firstIndex(where: { $0.id == id }) {
                recipe.masks[index].curve = newValue.isIdentity ? nil : newValue
            } else {
                recipe.curve = newValue
            }
        }
    }

    /// The mask whose curve the editor shows, when it shows one.
    var curveTargetMask: PhotoMask? {
        curveTargetMaskID.flatMap { id in recipe.masks.first { $0.id == id } }
    }

    /// Replace one channel's control points. The on-photo curve overlay calls
    /// this live inside a `beginContinuousChange` / `endContinuousChange` bracket,
    /// exactly like the grading rows, so a drag coalesces into one undo step.
    func setCurve(_ points: [CurvePoint], for channel: ToneCurveChannel) {
        editedCurve[channel] = points
        scheduleRender()
    }

    /// Replace one channel with a preset shape as a single undo step.
    func applyCurvePreset(_ preset: ToneCurvePreset, to channel: ToneCurveChannel) {
        guard editedCurve[channel] != preset.points else { return }
        beginContinuousChange()
        editedCurve[channel] = preset.points
        endContinuousChange()
        scheduleRender()
    }

    /// Edits the region curve. During a slider drag the caller brackets this
    /// with `beginContinuousChange` / `endContinuousChange`: one undo step.
    func updateCurveRegion(_ change: (inout ParametricCurve) -> Void) {
        if !isContinuousChange { recordHistory() }
        change(&editedCurve.region)
        scheduleRender(delay: isContinuousChange ? .milliseconds(30) : .milliseconds(90))
    }

    func resetCurveRegion() {
        guard editedCurve.region != .identity else { return }
        recordHistory()
        editedCurve.region = .identity
        scheduleRender()
    }

    /// Straighten one channel back to the identity line.
    func resetCurve(_ channel: ToneCurveChannel) {
        beginContinuousChange()
        editedCurve[channel] = ToneCurveAdjustments.linear
        endContinuousChange()
        scheduleRender()
    }

    /// Straighten every channel.
    func resetAllCurves() {
        beginContinuousChange()
        editedCurve = .identity
        endContinuousChange()
        scheduleRender()
    }
}
