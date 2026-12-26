import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Foundation
import GRDB
import os
import ShotDexKit

/// One editing session on the Mac (board `MAC_Edit`, FS-18.03): the photos
/// it can step through, the one open, its recipe and history, the preview,
/// the histogram and the save. File photos save on their own a moment after
/// each change (D16); a Photos library picture is row 40's (Done).
@MainActor
@Observable
final class MacEditorModel {
    enum Load: Equatable {
        case loading
        case ready
        /// Why this photo cannot be edited here, said on the canvas.
        case unavailable(String)
    }

    /// The tool the toolbar's capsule has on (rows 31–32; Mask, Heal and
    /// Markup are rows 34–36).
    enum Tool: String, CaseIterable, Identifiable {
        case adjust, crop, mask, heal, markup
        var id: String { rawValue }
    }

    enum SaveState: Equatable {
        case unchanged
        case saving
        case saved
        case failed
        /// A file photo's edit not written because saving needs ShotDex
        /// Unlock (FS-27 §5, row 29f): kept in this editor until bought.
        case held
    }

    /// What the toolbar's subtitle says of the photo open.
    struct Details: Equatable, Sendable {
        var fileName = ""
        var sourceName: String?
        var camera: String?
        var lens: String?
        var iso: Int?
        var focalLength: Double?
        var aperture: Double?
        var shutter: String?
        /// Full-frame equivalent, for a phone's built-in camera ("24 mm").
        var equivalentFocalLength: Double?
        /// When it was taken: Export's file names and Date Folders.
        var captureDate: Date?
    }

    let ids: [String]
    private(set) var index: Int
    var currentId: String { ids[index] }

    private(set) var load = Load.loading
    private(set) var details = Details()
    private(set) var recipe = PhotoEditRecipe.identity
    private(set) var history = PhotoEditHistory()
    private(set) var preview: CGImage?
    private(set) var histogram: PhotoHistogram?
    private(set) var clipping: CGImage?
    private(set) var saveState = SaveState.unchanged
    /// A render failed: the last good frame stays, with a line over it.
    private(set) var renderFailed = false
    /// Photos whose last write failed: their tile says so, and leaving or
    /// a click on "Couldn't Save" tries again.
    private(set) var failedIds: Set<String> = []
    /// Photos of the strip with a saved edit: their badge.
    private(set) var editedIds: Set<String> = []
    private(set) var isRAW = false
    /// The original's pixel size: Actual Size is drawn from it, not from
    /// whichever preview is up.
    private(set) var sourceSize = CGSize.zero

    /// Before and After (\): the original while held on.
    /// Crop shows the whole straightened photo with the frame over it; the
    /// render leaves the frame out (FS-18.03 §1b).
    var tool = Tool.adjust {
        didSet {
            guard tool != oldValue else { return }
            isStraightening = false
            isPickingColor = false
            if tool != .mask { thumbnailTask?.cancel() }
            if tool != .heal {
                visualizesSpots = false
                // Back in Heal later starts neutral: nothing picked, the brush is for new spots.
                selectedSpotId = nil
                selectedRedEyeId = nil
            }
            render(interactive: false)
        }
    }
    /// Straighten Tool: a line dragged over the photo levels it.
    var isStraightening = false
    /// Point Color's eyedropper: the canvas shows a loupe, a click adds a colour.
    var isPickingColor = false { didSet { if isPickingColor { showsBefore = false } } }
    /// The Point Color whose sliders show.
    var selectedPointColorId: UUID?
    /// An Upright or Auto pass is reading the photo.
    private(set) var isAnalyzing = false
    /// Which control started it: its spinner, not the other's.
    private(set) var analyzingUpright = false
    /// Said under Straighten or Upright when its pass found nothing to go on.
    private(set) var straightenNote: String?
    private(set) var uprightNote: String?

    var showsBefore = false {
        didSet {
            guard showsBefore != oldValue else { return }
            // The eyedropper reads the edited frame: it does not stay out over the original.
            if showsBefore { isPickingColor = false }
            render(interactive: false)
        }
    }
    var showsHighlightClipping = false { didSet { updateClipping() } }
    var showsShadowClipping = false { didSet { updateClipping() } }

    private let dependencies: MacDependencies
    private let renderer = PhotoRenderService()
    @ObservationIgnored private var source: PhotoRenderSourceInfo?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    /// Writes go one after another (a save, then a flush, never reversed).
    @ObservationIgnored private var writeTask: Task<Void, Never>?
    /// Recipes written or on their way, by photo: a photo opened again reads
    /// these before the database, which may not have them yet.
    @ObservationIgnored private var written: [String: PhotoEditRecipe] = [:]
    /// Which opening a render or clipping belongs to: older ones are dropped.
    @ObservationIgnored private var generation = 0
    /// The render wanted next, and whether one is running: latest wins, at
    /// most one in flight (the renderer's work cannot be cancelled midway).
    @ObservationIgnored private var wanted: (recipe: PhotoEditRecipe, interactive: Bool, overlay: UUID?, isPreview: Bool)?
    @ObservationIgnored private var isRendering = false
    /// A drag's starting recipe, recorded once the drag changes something.
    @ObservationIgnored private var dragStart: PhotoEditRecipe?
    /// The recipe when the drag began, kept until it ends: a straighten drag
    /// fits the frame from where it was, not from where the last frame left it.
    @ObservationIgnored private(set) var dragBase: PhotoEditRecipe?
    /// The last recipe sent to the renderer: a crop drag changes no pixel
    /// while Crop shows the whole photo, so it renders nothing.
    @ObservationIgnored private var lastRequested: (recipe: PhotoEditRecipe, interactive: Bool, overlay: UUID?)?
    /// The original, small, for Upright and Auto to read; made once a photo.
    @ObservationIgnored private var analysisImage: CGImage?
    /// The frame as it was before the photo was tilted: every angle fits it
    /// afresh, so turning back (or ↺) gives the frame its size back. Dropped
    /// once the frame itself changes.
    @ObservationIgnored private var straightenBase: NormalizedRect?
    /// Each photo's Undo, kept for the whole session: back on a photo, ⌘Z
    /// still reaches what was done to it.
    @ObservationIgnored private var histories: [String: PhotoEditHistory] = [:]
    @ObservationIgnored private var cleanImage: CGImage?
    /// A slider is held: frames render small and fast until it lets go.
    @ObservationIgnored private var isDragging = false
    /// The recipe last written: Saved means this equals the recipe.
    @ObservationIgnored private var savedRecipe = PhotoEditRecipe.identity

    // MARK: Photos library (FS-18.03 §2)

    /// The photo open is a Photos library picture: Done writes it back.
    private(set) var isPhotosLibrary = false
    /// The edit Photos holds for it (ShotDex's adjustment data); nil for none.
    var committedRecipe: PhotoEditRecipe?
    var doneState = DoneState.idle
    /// The Done writing now: a second Done, ◀ or ⌘Q waits for it.
    @ObservationIgnored var doneTask: Task<Bool, Never>?
    /// Where to go once the Done writing now lands.
    enum PendingTarget { case photo(Int), leave(() -> Void) }
    @ObservationIgnored var pendingTarget: PendingTarget?
    /// The reason Done failed is shown now (a leave or a step it blocked).
    var showsDoneFailure = false
    /// Which opening a Done belongs to: a new file lands only on the opening it was written for.
    var generationForDone: Int { generation }
    @ObservationIgnored let photosEditor: any MacPhotosEditing
    /// Photos opened on the JPEG of their RAW + JPEG pair this session.
    @ObservationIgnored var twinIds: Set<String> = []
    /// Every editor open, for ⌘Q: one with an edit Photos lacks writes it before the app goes.
    @ObservationIgnored static let live = NSHashTable<MacEditorModel>.weakObjects()
    /// Quit Anyway was chosen: ⌘Q stops writing to Photos (the drafts stay).
    static var quitsWithoutDone = false

    // MARK: ShotDex Unlock (FS-27 §5, row 29f)

    /// Taken when the editor opens: an editor that could save at some point
    /// since keeps saving (the start gate, AC-8, AC-27).
    var gateSession: GateSession
    /// The pill went up once this session.
    @ObservationIgnored var hasShownUnlockPill = false
    /// `Editing is free. Saving needs ShotDex Unlock.` over the photo, 4 s.
    var showsUnlockPill = false
    /// The Unlock sheet a gated Done, Save Copy, Export or Sync asks for.
    var unlockRequest: UnlockRequest?
    /// File photos' edits not written while saving needs the purchase — by
    /// photo, so stepping through the strip keeps them; written once bought.
    @ObservationIgnored var heldDrafts: [String: PhotoEditRecipe] = [:]
    /// Leaving with held edits asks first (Discard, or Unlock to save them).
    var asksDiscardHeld = false
    @ObservationIgnored var pendingHeldLeave: (() -> Void)?

    init(ids: [String], start: String, dependencies: MacDependencies) {
        // The photo the viewer showed is the one edited, wherever it is.
        let ids = ids.contains(start) ? ids : [start]
        self.ids = ids
        index = ids.firstIndex(of: start) ?? 0
        self.dependencies = dependencies
        gateSession = GateSession(startedWith: dependencies.access.state)
        #if DEBUG
        photosEditor = MacDemoLibrary.isOn ? MacDemoPhotosEditor() : MacPhotosLibraryEditor(renderer: PhotoRenderService(), prefersJPEG: { MacEditingDefaults.editsJPEG })
        #else
        photosEditor = MacPhotosLibraryEditor(renderer: PhotoRenderService(), prefersJPEG: { MacEditingDefaults.editsJPEG })
        #endif
        Self.live.add(self)
    }

    /// Editors whose Photos picture has an edit Photos does not have yet.
    static var pendingDones: [MacEditorModel] { live.allObjects.filter(\.donesOnLeave) }

    /// Done put a new file under the picture: renders read it from now on.
    func replaceSource(_ info: PhotoRenderSourceInfo) {
        source = info
        render(interactive: false)
    }

    // MARK: Opening

    func open() {
        // The first opening (and the page coming back): nothing to write first.
        openNow(at: index)
        loadEditedIds()
    }

    /// Steps to another photo of the strip; the one left has saved already —
    /// a Photos picture with an edit Photos lacks is written first (Done), and
    /// a failed write keeps it open with the reason (FS-18.03 §2).
    func open(at newIndex: Int) {
        guard ids.indices.contains(newIndex) else { return }
        guard donesOnLeave || doneTask != nil else { openNow(at: newIndex); return }
        // The latest ask wins; the Done in flight (or this one) takes the user there.
        pendingTarget = .photo(newIndex)
        if doneTask == nil { Task { await done() } }
    }

    /// After a Done landed: no second write.
    func openWithoutDone(at newIndex: Int) { openNow(at: newIndex) }

    /// The editor is going: an opening under way stops before it stores a session.
    func cancelOpening() {
        openTask?.cancel()
        generation += 1
    }

    private func openNow(at newIndex: Int) {
        guard ids.indices.contains(newIndex) else { return }
        flushSave()
        if isPhotosLibrary { photosEditor.close(currentId) }
        isPhotosLibrary = false
        committedRecipe = nil
        doneState = .idle
        histories[currentId] = history
        generation += 1
        renderTask?.cancel()
        wanted = nil
        index = newIndex
        load = .loading
        preview = nil
        histogram = nil
        clipping = nil
        cleanImage = nil
        source = nil
        straightenBase = nil
        analysisImage = nil
        lastRequested = nil
        straightenNote = nil
        uprightNote = nil
        analysisTask?.cancel()
        isAnalyzing = false
        analyzingUpright = false
        isStraightening = false
        isPickingColor = false
        activeStroke = nil
        thumbnailKey = nil
        brushErases = false
        markupNote = nil
        resolvedAutoAreas = []
        emptyAutoAreas = []
        selectedPointColorId = nil
        selectedSpotId = nil
        selectedRedEyeId = nil
        selectedMaskId = nil
        selectedComponentId = nil
        selectedOverlayId = nil
        previewTask?.cancel()
        previewRecipe = nil
        previewName = nil
        presetNote = nil
        // The one now open is the source, never a target of its own sync; a ⇧-click runs from here.
        syncTargets.remove(ids[newIndex])
        syncAnchor = newIndex
        historyBaseIsOpened = true
        snapshots = []
        filterThumbnails = [:]
        filterThumbnailsFor = nil
        maskThumbnails = [:]
        hiddenSpotIds = []
        offeredSources = [:]
        spotMap = nil
        healNote = nil
        dragStart = nil
        dragBase = nil
        isDragging = false
        history = histories[ids[newIndex]] ?? PhotoEditHistory()
        renderFailed = false
        saveState = .unchanged
        showsBefore = false
        let id = currentId
        let generation = self.generation
        let pending = written[id]
        let database = dependencies.database
        let dependencies = self.dependencies
        let renderer = self.renderer
        openTask?.cancel()
        openTask = Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) { () -> (PhotoEditRecipe?, Details) in
                let recipe = try? PhotoRecipeStore(database: database).recipe(photoId: id)
                return (recipe, Self.readDetails(id, database: database))
            }.value
            guard let self, !Task.isCancelled, generation == self.generation else { return }
            self.details = read.1
            self.loadSnapshots()
            let recipe = pending ?? read.0 ?? .identity
            self.recipe = recipe
            self.savedRecipe = recipe
            self.saveState = self.failedIds.contains(id) ? .failed : (recipe == .identity ? .unchanged : .saved)
            // An edit held for ShotDex Unlock earlier in this editor comes back, still unsaved.
            if self.heldDrafts[id] == nil, let parked = Self.parkedHeld.removeValue(forKey: id) { self.heldDrafts[id] = parked }
            if pending == nil, let held = self.heldDrafts[id], held != recipe {
                self.recipe = held
                self.saveState = .held
            }
            var opened: URL?
            if await MacPhotoFiles.isPhotosOnly(id, database: database) {
                // A Photos library picture: its original out of Photos, and the edit Photos holds.
                do {
                    let picture = try await self.photosEditor.open(id)
                    guard !Task.isCancelled, generation == self.generation else {
                        // Stepped on while it opened: its session goes, not a later one's.
                        if self.currentId != id { self.photosEditor.close(id) }
                        return
                    }
                    self.isPhotosLibrary = true
                    self.committedRecipe = picture.committed
                    // Photos holds the truth: leaving always writes (Done), so a draft
                    // from before Photos last changed is older than Photos — an edit made
                    // on the iPhone since must not be written over by it. A draft written
                    // after it is work that never reached Photos (a crash, a Done that
                    // failed as the window closed): it comes back, with Done lit.
                    let committed = picture.committed ?? .identity
                    let draftAt = await Task.detached(priority: .userInitiated) { () -> Int? in
                        try? database.reader.read { db in
                            try Int.fetchOne(db, sql: "SELECT updatedAt FROM photo_recipes WHERE photoId = ?", arguments: [id])
                        }
                    }.value
                    guard !Task.isCancelled, generation == self.generation else { return }
                    let draft = pending ?? read.0
                    let draftIsNewer = draft != nil && draft != committed
                        && (picture.modified.map { modified in draftAt.map { Double($0) > modified.timeIntervalSince1970 } ?? false } ?? true)
                    let start = draftIsNewer ? draft! : committed
                    self.recipe = start
                    self.savedRecipe = start
                    self.saveState = .unchanged
                    opened = picture.url
                } catch {
                    guard !Task.isCancelled, generation == self.generation else { return }
                    self.load = .unavailable(String(localized: "ShotDex couldn't read this picture from the Photos library. If it is in iCloud, check the connection, then open it again.",
                                                    comment: "Mac editor: a Photos library picture could not be read"))
                    return
                }
            } else {
                // A photo already edited keeps the file its edit was made on.
                let twin = MacEditingDefaults.editsTwin(id) || (MacEditingDefaults.editsJPEG && pending == nil && read.0 == nil)
                opened = await Self.sourceURL(id, dependencies: dependencies, prefersPairedJPEG: twin)
                if twin, let opened, !PairingRule.isRaw(opened.lastPathComponent) { self.twinIds.insert(id) }
            }
            guard let url = opened else {
                let reason = await Self.unavailableReason(id, dependencies: dependencies)
                guard !Task.isCancelled, generation == self.generation else { return }
                self.load = .unavailable(reason)
                return
            }
            do {
                let info = try await renderer.inspectSource(at: url)
                guard !Task.isCancelled, generation == self.generation else { return }
                self.source = info
                self.isRAW = info.isRAW
                self.sourceSize = CGSize(width: info.pixelWidth, height: info.pixelHeight)
                self.load = .ready
                self.render(interactive: false)
                // A held edit back on screen while saving is allowed (bought, or the
                // read answered, while it was away): written now, not left "Saving…".
                if !self.sessionHoldsWrites, self.heldDrafts[id] != nil { self.writeHeld() }
                if self.showsPresets { self.loadFilterThumbnails() }
            } catch {
                guard !Task.isCancelled, generation == self.generation else { return }
                self.load = .unavailable(String(localized: "ShotDex can't read this file.", comment: "Mac editor: the original could not be decoded"))
            }
        }
    }

    func step(by offset: Int) { open(at: index + offset) }

    /// The file the editor renders: the demo's picture, or a file photo's
    /// original when it is on this Mac. Photos library pictures come with
    /// row 40 (Done writes them back to Photos).
    private static func sourceURL(_ id: String, dependencies: MacDependencies, prefersPairedJPEG: Bool = false) async -> URL? {
        #if DEBUG
        if MacDemoLibrary.isOn, let url = await Task.detached(operation: { MacDemoLibrary.pictureFiles(for: [id]).first }).value { return url }
        #endif
        guard let file = await MacPhotoFiles.resolve(id, dependencies: dependencies, prefersPairedJPEG: prefersPairedJPEG),
              !file.isPlaceholder else { return nil }
        return file.url
    }

    private static func unavailableReason(_ id: String, dependencies: MacDependencies) async -> String {
        if let file = await MacPhotoFiles.resolve(id, dependencies: dependencies), file.isPlaceholder {
            return String(localized: "This photo is in iCloud Drive and not on this Mac yet. Download it in Finder, then edit it.",
                          comment: "Mac editor: the original is not on this Mac")
        }
        if await MacPhotoFiles.isPhotosOnly(id, database: dependencies.database) {
            return String(localized: "Photos library pictures can't be edited here yet. Photos in your folders and drives can.",
                          comment: "Mac editor: a Photos library picture")
        }
        return String(localized: "The file isn't reachable. Connect its drive or server, then edit it.",
                      comment: "Mac editor: a file photo whose drive or server is away")
    }

    nonisolated private static func readDetails(_ id: String, database: AppDatabase) -> Details {
        (try? database.reader.read { db -> Details in
            var details = Details()
            if let row = try Row.fetchOne(db, sql: """
                SELECT originalFilename, COALESCE(normalizedCameraModel, cameraModel) AS camera,
                       COALESCE(normalizedLensModel, lensModel) AS lens, iso, focalLength, aperture, shutterSpeedDisplay, creationDate,
                       COALESCE(equivalentFocalLength, focalLengthIn35mm) AS equivalentFocal
                FROM photo_metadata WHERE assetId = ?
                """, arguments: [id]) {
                details.fileName = row["originalFilename"] ?? ""
                details.camera = row["camera"]
                details.lens = row["lens"]
                details.iso = row["iso"]
                details.focalLength = row["focalLength"]
                details.aperture = row["aperture"]
                details.shutter = row["shutterSpeedDisplay"]
                details.equivalentFocalLength = row["equivalentFocal"]
                details.captureDate = (row["creationDate"] as Int64?).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            }
            details.sourceName = try String.fetchOne(db, sql: """
                SELECT s.name FROM photo_copies c JOIN sources s ON s.id = c.sourceId
                WHERE c.photoId = ? AND c.missingSince IS NULL ORDER BY c.kind = 'photos' LIMIT 1
                """, arguments: [id])
            return details
        }) ?? Details()
    }

    private func loadEditedIds() {
        let database = dependencies.database
        let ids = self.ids
        Task { [weak self] in
            let edited = await Task.detached(priority: .utility) { () -> Set<String> in
                let found = (try? database.reader.read { db in try String.fetchAll(db, sql: "SELECT photoId FROM photo_recipes") }) ?? []
                return Set(found).intersection(ids)
            }.value
            self?.editedIds = edited
        }
    }

    // MARK: Changing

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    /// A slider is grabbed: one history step for the whole drag.
    func beginChange() {
        dragStart = recipe
        dragBase = recipe
        isDragging = true
        // An edit is seen as it is made: Before gives way.
        showsBefore = false
    }

    /// While dragging: small fast frames. The drag's undo step is taken on
    /// its first real change, so a click that moves nothing leaves none.
    func set(_ kind: PhotoAdjustmentKind, to value: Double) {
        change { $0.adjustments[kind] = value }
    }

    /// A step of a drag (a slider, the crop frame): previewed, recorded once.
    func change(_ body: (inout PhotoEditRecipe) -> Void) {
        endPreview()
        var next = recipe
        body(&next)
        guard next != recipe else { return }
        if let start = dragStart {
            history.record(start)
            dragStart = nil
        }
        recipe = next
        render(interactive: isDragging)
    }

    /// The slider let go: the full preview, then the save.
    func endChange() {
        let moved = dragStart == nil
        dragStart = nil
        dragBase = nil
        isDragging = false
        guard moved else { return }
        render(interactive: false)
        scheduleSave()
    }

    /// A change made in one step (a typed value, Reset, a menu).
    func apply(_ change: (inout PhotoEditRecipe) -> Void) {
        endPreview()
        var next = recipe
        change(&next)
        guard next != recipe else { return }
        showsBefore = false
        history.record(recipe)
        recipe = next
        render(interactive: false)
        scheduleSave()
    }

    func undo() {
        endPreview()
        straightenBase = nil
        guard let previous = history.undo(current: recipe) else { return }
        recipe = previous
        reconcileSelection()
        render(interactive: false)
        scheduleSave()
    }

    func redo() {
        endPreview()
        straightenBase = nil
        guard let next = history.redo(current: recipe) else { return }
        recipe = next
        reconcileSelection()
        render(interactive: false)
        scheduleSave()
    }

    /// After Undo or Redo: a picked spot, eye or colour that is no longer there is not picked.
    private func reconcileSelection() {
        activeStroke = nil
        if let id = selectedSpotId, !recipe.healing.contains(where: { $0.id == id }) { selectedSpotId = nil }
        if let id = selectedRedEyeId, !recipe.redEyes.contains(where: { $0.id == id }) { selectedRedEyeId = nil }
        if let id = selectedPointColorId, !recipe.color.points.contains(where: { $0.id == id }) { selectedPointColorId = nil }
        if let id = selectedMaskId, !recipe.masks.contains(where: { $0.id == id }) { selectMask(nil) }
        if let id = selectedOverlayId, !recipe.overlays.contains(where: { $0.id == id }) { selectedOverlayId = nil }
        if selectedMaskId != nil, let id = selectedComponentId, selectedMask?.components.contains(where: { $0.id == id }) != true {
            selectedComponentId = selectedMask?.components.last?.id
        }
    }

    /// Revert to Original…: the photo as it came, kept undoable.
    func revert() {
        apply { $0 = .identity }
    }

    // MARK: Color (FS-18.03 §1c)

    /// The edited frame as the canvas shows it, for the eyedropper: the
    /// colour picked is the colour seen (Lightroom; the iPhone does the same).
    var samplingImage: CGImage? { cleanImage }

    var selectedPointColor: PointColorAdjustment? {
        recipe.color.points.first { $0.id == selectedPointColorId } ?? recipe.color.points.last
    }

    var canAddPointColor: Bool { recipe.color.points.count < PointColorAdjustment.maximumCount }

    /// A click with the eyedropper: the colour under it becomes a new point,
    /// selected; the eyedropper puts itself away.
    func addPointColor(at point: NormalizedPoint) {
        // Nothing to read yet (the frame is still drawing): the eyedropper stays out.
        guard canAddPointColor, let image = cleanImage,
              let rgb = MacColorSampler.color(in: image, at: point) else { return }
        isPickingColor = false
        let hsv = ColorRenderMath.hsv(fromRed: rgb.x, green: rgb.y, blue: rgb.z)
        let added = PointColorAdjustment(referenceHue: hsv.hue, referenceSaturation: hsv.saturation, referenceValue: hsv.value)
        apply { $0.color.points.append(added) }
        selectedPointColorId = added.id
    }

    func removeSelectedPointColor() {
        guard let id = selectedPointColor?.id else { return }
        apply { $0.color.points.removeAll { $0.id == id } }
        selectedPointColorId = recipe.color.points.last?.id
    }

    /// One slider of the selected point (a drag step or a typed value).
    func changeSelectedPointColor(inOneStep: Bool = false, _ body: @escaping (inout PointColorAdjustment) -> Void) {
        guard let id = selectedPointColor?.id else { return }
        let update: (inout PhotoEditRecipe) -> Void = { recipe in
            if let index = recipe.color.points.firstIndex(where: { $0.id == id }) { body(&recipe.color.points[index]) }
        }
        if inOneStep { apply(update) } else { change(update) }
    }

    // MARK: Sync (FS-18.03 §3)

    /// Photos ⌘-clicked in the filmstrip besides the one open: the ones a sync writes to.
    var syncTargets: Set<String> = []
    /// The Sync sheet is up.
    var asksSync = false

    // MARK: Export (FS-18.03 §4)

    /// The Save and Export sheet is up.
    var asksExport = false
    /// What the last export of this photo came to, said in the toolbar.
    var exportNote: MacExportNote?
    @ObservationIgnored var exportTask: Task<Void, Never>?
    /// An export is writing: a second click on Export does not start another.
    var isExporting = false
    /// The file the editor renders, for the export.
    var exportSource: PhotoRenderSourceInfo? { source }
    /// The export's own renderer: a full-size render and its estimates never
    /// queue in front of the editor's previews.
    var exportRenderer: PhotoRenderService { exportService }
    @ObservationIgnored private let exportService = PhotoRenderService()
    /// A photo the sync cannot write, and why — said in the sheet before anything is written.
    struct SyncSkip: Identifiable, Equatable {
        let id: String
        let name: String
        let reason: String
    }
    private(set) var syncSkips: [SyncSkip] = []
    private(set) var isCheckingSync = false
    private(set) var isSyncing = false
    /// "Syncing 2 of 4…" while the files are written.
    private(set) var syncProgress: (done: Int, total: Int)?
    private(set) var syncNote: String? {
        didSet {
            // The note says its piece and goes.
            noteTask?.cancel()
            guard syncNote != nil else { return }
            noteTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.syncNote = nil
            }
        }
    }
    @ObservationIgnored private var noteTask: Task<Void, Never>?

    /// ⌘-click: in or out of the sync; Shift-click: every photo between the last one picked and this.
    @ObservationIgnored private var syncAnchor: Int?
    func toggleSyncTarget(at index: Int, extending: Bool) {
        guard ids.indices.contains(index) else { return }
        let id = ids[index]
        guard id != currentId else { return }
        if extending, let anchor = syncAnchor {
            for i in min(anchor, index)...max(anchor, index) where ids[i] != currentId { syncTargets.insert(ids[i]) }
        } else if syncTargets.contains(id) {
            syncTargets.remove(id)
        } else {
            syncTargets.insert(id)
        }
        syncAnchor = index
    }

    /// The targets a sync will write: picked, and not named in the skip list.
    var writableSyncTargets: [String] {
        let skipped = Set(syncSkips.map(\.id))
        return orderedSyncTargets.filter { !skipped.contains($0) }
    }

    /// The order the filmstrip has them in.
    var orderedSyncTargets: [String] { ids.filter { syncTargets.contains($0) } }

    /// Opening the sheet: which photos cannot be written, worked out off the main actor.
    @ObservationIgnored private var checkTask: Task<Void, Never>?

    func checkSyncTargets() {
        let targets = orderedSyncTargets, dependencies = self.dependencies, renderer = self.renderer
        isCheckingSync = true
        syncSkips = []
        syncNote = nil
        checkTask?.cancel()
        checkTask = Task { [weak self] in
            var skips: [SyncSkip] = []
            for id in targets {
                let name = await Task.detached(priority: .userInitiated) { Self.readDetails(id, database: dependencies.database).fileName }.value
                guard let url = await Self.sourceURL(id, dependencies: dependencies) else {
                    skips.append(SyncSkip(id: id, name: name, reason: await Self.unavailableReason(id, dependencies: dependencies)))
                    continue
                }
                // The renderer is an actor: the decode check runs there, not on the main actor.
                let readable = (try? await renderer.inspectSource(at: url)) != nil
                if Task.isCancelled { return }
                if !readable {
                    skips.append(SyncSkip(id: id, name: name, reason: String(localized: "macOS can't read this file. Convert it to DNG, then sync again.",
                                                                               comment: "Mac editor sync: a RAW the system cannot decode")))
                }
            }
            guard let self, !Task.isCancelled, targets == self.orderedSyncTargets else { return }
            self.syncSkips = skips
            self.isCheckingSync = false
        }
    }

    /// Sync: the ticked groups of this photo's edit onto each target that can take it.
    /// Each photo keeps a step in its own Undo; files are written one after another.
    func sync(_ groups: EditorSyncGroups) {
        let source = recipe
        let skipped = Set(syncSkips.map(\.id))
        let targets = orderedSyncTargets.filter { !skipped.contains($0) }
        guard !targets.isEmpty, !isSyncing else { return }
        flushSave()
        isSyncing = true
        syncProgress = (0, targets.count)
        let store = PhotoRecipeStore(database: dependencies.database), sidecars = dependencies.sidecarQueue
        // After any autosave still on its way, never beside it: the last write wins.
        let previous = writeTask
        let run = Task { [weak self] in
            await previous?.value
            var written: [(id: String, before: PhotoEditRecipe, after: PhotoEditRecipe)] = []
            var failedIds: [String] = []
            for id in targets {
                // An edit held for ShotDex Unlock is the photo's edit too: synced onto, not over.
                let pending = self?.written[id] ?? self?.heldDrafts[id]
                let result = await Task.detached(priority: .userInitiated) { () -> (PhotoEditRecipe, PhotoEditRecipe)? in
                    // A recipe that cannot be read is not taken as empty: that would wipe its other groups.
                    let before: PhotoEditRecipe
                    if let pending { before = pending } else {
                        // No row is an unedited photo; a read that throws is not.
                        do { before = try store.recipe(photoId: id) ?? .identity } catch { return nil }
                    }
                    let after = groups.apply(source, onto: before)
                    guard after != before else { return (before, after) }
                    return (try? store.save(after, photoId: id)) != nil ? (before, after) : nil
                }.value
                if let result {
                    written.append((id, result.0, result.1))
                    self?.heldDrafts[id] = nil
                    if result.0 != result.1 { self?.written[id] = result.1 }
                } else {
                    failedIds.append(id)
                }
                self?.syncProgress = (written.count + failedIds.count, targets.count)
            }
            let changed = written.filter { $0.before != $0.after }
            await sidecars.schedule(changed.map(\.id))
            guard let self else { return }
            for id in failedIds { self.failedIds.insert(id) }
            for item in changed {
                self.failedIds.remove(item.id)
                var history = self.histories[item.id] ?? PhotoEditHistory()
                history.record(item.before)
                self.histories[item.id] = history
                if item.after == .identity { self.editedIds.remove(item.id) } else { self.editedIds.insert(item.id) }
            }
            self.isSyncing = false
            self.syncProgress = nil
            // Done: the picks go, the strip is itself again, and the note says how to undo.
            self.syncTargets = []
            self.syncNote = failedIds.isEmpty
                ? MacInflect.string("Synced to ^[\(changed.count) photo](inflect: true). ⌘Z in each photo undoes it.", comment: "Mac editor sync: done")
                : MacInflect.string("Synced to ^[\(changed.count) photo](inflect: true); \(failedIds.count) couldn't be saved.", comment: "Mac editor sync: some failed")
        }
        writeTask = run
    }

    // MARK: Presets, Snapshots, History (FS-18.03 §1g)

    /// The panel where the sidebar was: Presets, Snapshots, History.
    var showsPresets = false
    /// The user's looks (`LookPresetStore`, shared with the iPhone's file).
    @ObservationIgnored private lazy var lookStore: LookPresetStore = {
        #if DEBUG
        // The demo library never touches the user's own looks.
        if MacDemoLibrary.isOn {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexDemoLooks", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            return LookPresetStore(directory: folder,
                                   defaults: UserDefaults(suiteName: "ShotDexDemoLooks") ?? .standard)
        }
        #endif
        return LookPresetStore()
    }()
    private(set) var myLooks: [LookPreset] = []
    /// A look under the pointer: the canvas shows it, nothing is applied.
    private(set) var previewRecipe: PhotoEditRecipe?
    private(set) var previewName: String?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    private(set) var snapshots: [EditorSnapshot] = []
    /// Each built-in look on this photo, small, for the preset rows (made off main, once a photo).
    private(set) var filterThumbnails: [PhotoFilter: CGImage] = [:]
    @ObservationIgnored private var filterThumbnailsFor: String?

    func loadFilterThumbnails() {
        guard let source, filterThumbnailsFor != currentId else { return }
        filterThumbnailsFor = currentId
        let recipe = self.recipe, renderer = self.renderer, generation = self.generation
        Task { [weak self] in
            let filters = PhotoFilter.allCases.filter { $0 != .original }
            let images = try? await renderer.filterThumbnails(source: source, recipe: recipe, filters: filters, maximumDimension: 72)
            guard let self, generation == self.generation, let images else { return }
            self.filterThumbnails = images.images
        }
    }
    /// Said under the presets when a save, a rename or an export did not go.
    private(set) var presetNote: String?

    func loadLooks() {
        lookStore.reload()
        myLooks = lookStore.presets
    }

    /// Hovering a look: shown after a short pause (a sweep down the list draws nothing).
    func preview(_ recipe: PhotoEditRecipe?, name: String?) {
        previewTask?.cancel()
        guard let recipe else {
            guard previewRecipe != nil else { return }
            previewRecipe = nil
            previewName = nil
            render(interactive: false)
            return
        }
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard let self, !Task.isCancelled else { return }
            self.previewRecipe = recipe
            self.previewName = name
            self.render(interactive: false)
        }
    }

    /// Any real change ends a preview: the canvas shows the photo again.
    private func endPreview() {
        previewTask?.cancel()
        guard previewRecipe != nil else { return }
        previewRecipe = nil
        previewName = nil
    }

    func lookPreview(_ preset: LookPreset) -> PhotoEditRecipe { preset.applied(onto: recipe) }

    func filterPreview(_ filter: PhotoFilter) -> PhotoEditRecipe {
        var next = recipe
        next.filter = filter
        next.lutID = nil
        return next
    }

    // (No separate preview(nil) here: apply ends the preview itself, so the
    // frame goes from the preview straight to the applied look, no flash between.)
    func applyLook(_ preset: LookPreset) {
        presetNote = nil
        apply { $0 = preset.applied(onto: $0) }
    }

    func applyFilter(_ filter: PhotoFilter) {
        presetNote = nil
        apply { $0.filter = filter; $0.lutID = nil }
    }

    func isApplied(_ preset: LookPreset) -> Bool { preset.applied(onto: recipe) == recipe && !preset.recipe.isIdentity }

    /// + in Presets: this photo's look as a new My Look.
    func saveLook(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            presetNote = String(localized: "A look needs a name.", comment: "Mac editor presets: empty name")
            return
        }
        // Saving over a look by name would quietly rebuild it: say so instead.
        if myLooks.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            presetNote = String(localized: "There is already a look named “\(trimmed)”. Use Update with Current Settings, or choose another name.",
                                comment: "Mac editor presets: name taken on save")
            return
        }
        guard lookStore.save(recipe, name: trimmed) != nil else {
            presetNote = String(localized: "This photo has no look to save yet.", comment: "Mac editor presets: an identity recipe")
            return
        }
        presetNote = nil
        myLooks = lookStore.presets
    }

    var suggestedLookName: String { lookStore.suggestedName() }

    func renameLook(_ preset: LookPreset, to name: String) {
        switch lookStore.rename(preset, to: name) {
        case .some(.nameTaken(let suggestion)):
            presetNote = String(localized: "“\(name)” is taken — try “\(suggestion)”.", comment: "Mac editor presets: rename refused")
        case .some(.emptyName):
            presetNote = String(localized: "A look needs a name.", comment: "Mac editor presets: empty name")
        case nil:
            presetNote = nil
        }
        myLooks = lookStore.presets
    }

    /// Update with Current Settings: the look takes this photo's settings, keeping its name and place.
    func updateLook(_ preset: LookPreset) {
        let look = EditorSyncScope.look.apply(recipe, onto: .identity)
        guard !look.isIdentity else {
            presetNote = String(localized: "This photo has no look to save yet.", comment: "Mac editor presets: an identity recipe")
            return
        }
        // In place: an imported look keeps its source, named settings and original file.
        var updated = preset
        updated.recipe = look
        updated.createdAt = Date()
        lookStore.replace(updated)
        presetNote = String(localized: "“\(preset.name)” now has this photo's settings.", comment: "Mac editor presets: Update done")
        myLooks = lookStore.presets
    }

    func duplicateLook(_ preset: LookPreset) {
        var copy = preset
        copy.id = UUID()
        copy.name = lookStore.freeName(like: preset.name, except: copy.id)
        copy.createdAt = Date()
        // The copy is the user's own: the original file and the receive belong to the first.
        copy.originalPresetFile = nil
        copy.receiveID = nil
        lookStore.replace(copy)
        myLooks = lookStore.presets
    }

    func deleteLook(_ preset: LookPreset) {
        lookStore.delete(preset)
        myLooks = lookStore.presets
    }

    func reportExportFailure() {
        presetNote = String(localized: "ShotDex couldn't write that look.", comment: "Mac editor presets: export failed")
    }

    /// A built-in look's name as the user renamed it (shared with the iPhone).
    func filterName(_ filter: PhotoFilter) -> String { lookStore.displayName(of: filter) }

    /// A look as a file in the temporary folder, ready to save or share.
    func exportLook(_ preset: LookPreset, asXMP: Bool) -> URL? {
        do {
            if asXMP {
                let output = LookXMPWriter.write(preset)
                return try LookExport.write(output.data, name: preset.name, pathExtension: "xmp")
            }
            return try LookExport.shotdexLookFile(for: .look(preset)) { _ in nil }
        } catch {
            presetNote = String(localized: "ShotDex couldn't write that look.", comment: "Mac editor presets: export failed")
            return nil
        }
    }

    // Snapshots: this photo's recipe as it stands, named, in the database.

    @ObservationIgnored private var snapshotTask: Task<Void, Never>?

    func loadSnapshots() {
        let store = EditorSnapshotStore(database: dependencies.database), id = currentId, generation = self.generation
        snapshotTask?.cancel()
        snapshotTask = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { (try? store.snapshots(photoId: id)) ?? [] }.value
            guard let self, !Task.isCancelled, generation == self.generation else { return }
            self.snapshots = found
        }
    }

    func addSnapshot(named name: String) {
        let store = EditorSnapshotStore(database: dependencies.database), id = currentId, recipe = self.recipe
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task { [weak self] in
            let saved = await Task.detached(priority: .userInitiated) { (try? store.add(name: trimmed, recipe: recipe, photoId: id)) != nil }.value
            guard let self else { return }
            self.presetNote = saved ? nil : String(localized: "ShotDex couldn't keep that snapshot.", comment: "Mac editor: a snapshot failed to save")
            self.loadSnapshots()
        }
    }

    func applySnapshot(_ snapshot: EditorSnapshot) {
        apply { $0 = snapshot.recipe }
    }

    func deleteSnapshot(_ snapshot: EditorSnapshot) {
        let store = EditorSnapshotStore(database: dependencies.database)
        Task { [weak self] in
            await Task.detached(priority: .userInitiated) { try? store.delete(id: snapshot.id) }.value
            self?.loadSnapshots()
        }
    }

    var suggestedSnapshotName: String {
        let taken = Set(snapshots.map(\.name))
        let number = (1...).first { !taken.contains(String(localized: "Snapshot \($0)", comment: "Mac editor: a new snapshot's name")) } ?? 1
        return String(localized: "Snapshot \(number)", comment: "Mac editor: a new snapshot's name")
    }

    // History: every step of this photo's session, newest at the top.

    /// Oldest first, each with what it did; `current` marks the state shown.
    /// Whether the oldest step kept is still the photo as opened (not after Clear, or once the oldest fell off the end).
    @ObservationIgnored private var historyBaseIsOpened = true
    /// Labels of steps that do not touch the current one, while the stacks stay as they are.
    @ObservationIgnored private var historyLabelCache: (key: [Int], labels: [Int: String]) = ([], [:])

    var historySteps: [(index: Int, label: String)] {
        let steps = history.timeline(current: recipe)
        let current = history.currentIndex
        let key = [history.undoDepth, steps.count]
        if historyLabelCache.key != key { historyLabelCache = (key, [:]) }
        let base = historyBaseIsOpened && history.undoDepth < 100
            ? String(localized: "Opened", comment: "Mac editor history: the photo as opened")
            : String(localized: "Earlier", comment: "Mac editor history: the oldest step kept, not the photo as opened")
        return steps.indices.map { index in
            guard index > 0 else { return (index, base) }
            // A step next to the current one changes with every slider move; the others do not.
            if index != current, index - 1 != current, let cached = historyLabelCache.labels[index] { return (index, cached) }
            let label = EditorAdjustmentSummary.describeChange(from: steps[index - 1], to: steps[index])
            if index != current, index - 1 != current { historyLabelCache.labels[index] = label }
            return (index, label)
        }
    }

    var historyIndex: Int { history.currentIndex }

    /// A click on a step: the photo as it was then; later steps stay until something new is done.
    func jumpHistory(to index: Int) {
        endPreview()
        guard let state = history.jump(to: index, current: recipe) else { return }
        straightenBase = nil
        recipe = state
        reconcileSelection()
        render(interactive: false)
        scheduleSave()
    }

    func clearHistory() {
        history.clear()
        historyBaseIsOpened = false
        histories[currentId] = history
    }

    // MARK: Markup (FS-18.03 §1f)

    var selectedOverlayId: UUID?
    /// A new text layer: its words field takes the keys, words selected.
    var focusesLayerWords = 0
    /// A layer picked in the list or just added (not text): the photo takes the keys, so Delete reaches it.
    var givesCanvasKeys = 0
    var selectedOverlay: PhotoOverlay? { recipe.overlays.first { $0.id == selectedOverlayId } }
    /// Where a signature or picture layer's image is kept (the kit's store, shared with the renderer).
    nonisolated static let overlayImages = OverlayImageStore()

    /// Add Layer: a text, a shape or a magnifier in its kind's default place, picked.
    func addOverlay(_ overlay: PhotoOverlay) {
        var layer = overlay
        if layer.kind == .text, layer.text.isEmpty {
            layer.text = String(localized: "Text", comment: "Mac editor markup: a new text layer's words")
        }
        apply { $0.overlays.append(layer) }
        selectedOverlayId = layer.id
        if layer.kind == .text { focusesLayerWords += 1 } else { givesCanvasKeys += 1 }
    }

    /// Image…: a picture file chosen in the open panel, kept in the overlay store.
    func addImageOverlay(from url: URL) {
        let photo = currentId, generation = self.generation
        Task { [weak self] in
            let id: UUID? = await Task.detached(priority: .userInitiated) {
                // At most 2048 px: the renderer keeps these images whole in its cache.
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceThumbnailMaxPixelSize: 2048,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                      ] as CFDictionary) else { return nil }
                let data = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
                CGImageDestinationAddImage(destination, image, nil)
                guard CGImageDestinationFinalize(destination) else { return nil }
                return try? Self.overlayImages.store(pngData: data as Data)
            }.value
            // Another photo opened meanwhile: the picture is not this one's.
            guard let self, photo == self.currentId, generation == self.generation else { return }
            guard let id else {
                self.markupNote = String(localized: "ShotDex can't read that picture.", comment: "Mac editor markup: an image layer's file failed")
                return
            }
            self.markupNote = nil
            self.addOverlay(PhotoOverlay.image(id: id, assetIdentifier: nil))
        }
    }

    /// Said under the layer list when a picture could not be added.
    private(set) var markupNote: String?

    func updateOverlay(_ id: UUID, inOneStep: Bool = true, _ body: @escaping (inout PhotoOverlay) -> Void) {
        let update: (inout PhotoEditRecipe) -> Void = { recipe in
            if let index = recipe.overlays.firstIndex(where: { $0.id == id }) { body(&recipe.overlays[index]) }
        }
        if inOneStep { apply(update) } else { change(update) }
    }

    func deleteOverlay(_ id: UUID) {
        apply { $0.overlays.removeAll { $0.id == id } }
        if selectedOverlayId == id { selectedOverlayId = nil }
    }

    /// "Text 1", "Arrow 2": the layer's kind and its place among layers of that kind.
    func overlayTitle(_ overlay: PhotoOverlay) -> String {
        if !overlay.name.isEmpty { return overlay.name }
        let same = recipe.overlays.filter { MacMarkupWords.kindName($0) == MacMarkupWords.kindName(overlay) }
        let number = (same.firstIndex { $0.id == overlay.id } ?? 0) + 1
        return "\(MacMarkupWords.kindName(overlay)) \(number)"
    }

    // MARK: Mask (FS-18.03 §1e)

    var selectedMaskId: UUID? { didSet { if selectedMaskId != oldValue { render(interactive: false) } } }
    var selectedComponentId: UUID?
    /// The picked mask in red over the photo (board: on by default).
    var showsMaskOverlay = true { didSet { render(interactive: false) } }
    var brushErases = false
    /// Brush diameter as a fraction of the short edge, feather, flow (the iPhone's units).
    var brushSize = 0.12
    var brushFeather = 0.45
    var brushFlow = 0.8
    /// Automatic areas (Subject, Sky, Object, People, Depth) the renderer has
    /// worked out, and those that came back empty: "detecting…", "nothing found".
    private(set) var resolvedAutoAreas: Set<UUID> = []
    private(set) var emptyAutoAreas: Set<UUID> = []
    /// A mask slider is held: the red steps aside so the change is seen.
    var hidesOverlayWhileAdjusting = false { didSet { if hidesOverlayWhileAdjusting != oldValue { render(interactive: false) } } }
    /// Each mask's shape, small, for the list.
    private(set) var maskThumbnails: [UUID: CGImage] = [:]
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    /// The stroke being painted, by its owner — not whatever area is picked when the next point comes.
    @ObservationIgnored private var activeStroke: (mask: UUID, component: UUID, index: Int)?
    /// The mask shapes the thumbnails were made for: they are made again only when one changes.
    @ObservationIgnored private var thumbnailKey: [PhotoMask]?

    var selectedMask: PhotoMask? { recipe.masks.first { $0.id == selectedMaskId } }
    var selectedComponent: PhotoMaskComponent? { selectedMask?.components.first { $0.id == selectedComponentId } }
    private var maskIndex: Int? { recipe.masks.firstIndex { $0.id == selectedMaskId } }

    /// + › a kind: a new mask "Mask n" with that one area, picked.
    func addMask(_ option: EditorNewMaskOption) {
        var component = PhotoMaskComponent(kind: option.componentKind)
        // Background is Subject inverted — on the area, not the mask: an inverted
        // mask would invert every area added to it later as well.
        component.isInverted = option.startsInverted
        let mask = PhotoMask(name: String(localized: "Mask \(recipe.masks.count + 1)", comment: "Mac editor mask: a new mask's name"),
                             component: component)
        apply { $0.masks.append(mask) }
        selectedMaskId = mask.id
        selectedComponentId = component.id
    }

    /// Add / Subtract / Intersect › a kind: one more area in the picked mask
    /// (a new mask when none is picked — the first area always adds).
    func addArea(_ option: EditorNewMaskOption, _ operation: MaskBlendOperation) {
        guard let index = maskIndex else { addMask(option); return }
        var component = PhotoMaskComponent(kind: option.componentKind, operation: operation)
        component.isInverted = option.startsInverted
        apply { $0.masks[index].components.append(component) }
        selectedComponentId = component.id
    }

    /// Delete / ⌘⌫ in Mask: the picked area, or the mask when it is the last one.
    func deleteSelectedMaskPart() {
        guard let mask = selectedMask else { return }
        if let component = selectedComponentId, mask.components.count > 1 {
            deleteComponent(component, in: mask.id)
        } else {
            deleteMask(mask.id)
        }
    }

    func selectMask(_ id: UUID?) {
        selectedMaskId = id
        selectedComponentId = selectedMask?.components.last?.id
    }

    func selectComponent(_ id: UUID, in mask: UUID) {
        selectedMaskId = mask
        selectedComponentId = id
    }

    func updateMask(_ id: UUID, inOneStep: Bool = true, _ body: @escaping (inout PhotoMask) -> Void) {
        let update: (inout PhotoEditRecipe) -> Void = { recipe in
            if let index = recipe.masks.firstIndex(where: { $0.id == id }) { body(&recipe.masks[index]) }
        }
        if inOneStep { apply(update) } else { change(update) }
    }

    func updateComponent(inOneStep: Bool = false, _ body: @escaping (inout PhotoMaskComponent) -> Void) {
        guard let maskId = selectedMaskId, let componentId = selectedComponentId else { return }
        updateMask(maskId, inOneStep: inOneStep) { mask in
            if let index = mask.components.firstIndex(where: { $0.id == componentId }) { body(&mask.components[index]) }
        }
    }

    func renameMask(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updateMask(id) { $0.name = trimmed }
    }

    func duplicateMask(_ id: UUID) {
        guard var copy = recipe.masks.first(where: { $0.id == id }) else { return }
        copy.id = UUID()
        copy.components = copy.components.map { var c = $0; c.id = UUID(); return c }
        copy.name = String(localized: "\(copy.name) Copy", comment: "Mac editor mask: a duplicated mask's name")
        let duplicate = copy
        apply { recipe in
            let at = (recipe.masks.firstIndex { $0.id == id } ?? recipe.masks.count - 1) + 1
            recipe.masks.insert(duplicate, at: at)
        }
        selectMask(duplicate.id)
    }

    func deleteMask(_ id: UUID) {
        apply { $0.masks.removeAll { $0.id == id } }
        if selectedMaskId == id { selectMask(nil) }
    }

    func deleteComponent(_ id: UUID, in maskId: UUID) {
        guard let mask = recipe.masks.first(where: { $0.id == maskId }) else { return }
        // The last area goes with its mask: a mask with no area masks nothing.
        if mask.components.count <= 1 { deleteMask(maskId); return }
        updateMask(maskId) { $0.components.removeAll { $0.id == id } }
        if selectedComponentId == id { selectedComponentId = recipe.masks.first { $0.id == maskId }?.components.last?.id }
    }

    /// The picked brush area: a stroke starts where the pointer went down.
    func beginBrushStroke(at point: NormalizedPoint) {
        guard let component = selectedComponent, component.kind == .brush, let maskId = selectedMaskId else { return }
        beginChange()
        let stroke = BrushStroke(points: [point], size: brushSize, feather: brushFeather, flow: brushFlow, isEraser: brushErases)
        updateComponent { $0.brushStrokes.append(stroke) }
        activeStroke = (maskId, component.id, component.brushStrokes.count)
    }

    func continueBrushStroke(at point: NormalizedPoint) {
        guard let active = activeStroke,
              let component = recipe.masks.first(where: { $0.id == active.mask })?.components.first(where: { $0.id == active.component }),
              let stroke = component.brushStrokes[safe: active.index] else { return }
        if let last = stroke.points.last, hypot(point.x - last.x, point.y - last.y) <= 0.002 { return }
        updateMask(active.mask, inOneStep: false) { mask in
            guard let c = mask.components.firstIndex(where: { $0.id == active.component }),
                  mask.components[c].brushStrokes.indices.contains(active.index) else { return }
            mask.components[c].brushStrokes[active.index].points.append(point)
        }
    }

    func endBrushStroke() {
        guard activeStroke != nil else { return }
        activeStroke = nil
        endChange()
    }

    /// A drag over the photo for a gradient: linear from start to end;
    /// radial centred on the start, the drag giving its two radii.
    func setGradient(start: NormalizedPoint, end: NormalizedPoint) {
        guard let kind = selectedComponent?.kind else { return }
        switch kind {
        case .linearGradient:
            updateComponent { $0.startPoint = start; $0.endPoint = end }
        case .radialGradient:
            updateComponent {
                $0.center = start
                $0.radiusX = min(1, max(0.02, abs(end.x - start.x)))
                $0.radiusY = min(1, max(0.02, abs(end.y - start.y)))
            }
        default:
            break
        }
    }

    /// Object: the click picks it. Color Range: the click samples the colour shown.
    func setMaskPoint(_ point: NormalizedPoint) {
        guard let kind = selectedComponent?.kind else { return }
        switch kind {
        case .object:
            updateComponent(inOneStep: true) { $0.objectPoint = point }
        case .colorRange:
            guard let image = cleanImage, let rgb = MacColorSampler.color(in: image, at: point) else { return }
            updateComponent(inOneStep: true) { $0.sampledRed = rgb.x; $0.sampledGreen = rgb.y; $0.sampledBlue = rgb.z }
        default:
            break
        }
    }

    /// The masks' shapes for the list, made off the main actor after a settled frame.
    private func refreshMaskThumbnails() {
        guard tool == .mask, !recipe.masks.isEmpty, let source else { return }
        // Only a change of shape: a mask's sliders, tint or curve do not move it.
        let key = recipe.masks.map { mask -> PhotoMask in
            var shape = mask
            shape.adjustments = .zero
            shape.tint = nil
            shape.curve = nil
            shape.pointColors = nil
            shape.name = ""
            return shape
        }
        guard key != thumbnailKey else { return }
        thumbnailKey = key
        thumbnailTask?.cancel()
        let recipe = self.recipe, renderer = self.renderer, generation = self.generation
        thumbnailTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let images = try? await renderer.maskThumbnails(source: source, recipe: recipe, maximumDimension: 80)
            guard let self, !Task.isCancelled, generation == self.generation, let images else { return }
            self.maskThumbnails = images.images
        }
    }

    // MARK: Heal (FS-18.03 §1d)

    enum HealMode: String, CaseIterable, Identifiable {
        case heal, clone, redEye
        var id: String { rawValue }
        var spotMode: PhotoHealingMode? { self == .heal ? .heal : self == .clone ? .clone : nil }
    }

    /// What a click or a stroke on the photo makes; also the selected spot's mode.
    private(set) var healMode = HealMode.heal
    /// A new spot's size (fraction of the short edge), feather and opacity;
    /// the sliders show the selected spot's own once one is picked.
    var healRadius = 0.03
    var healFeather = 0.5
    var healOpacity = 1.0
    var redEyePupil = 0.5
    var redEyeDarken = 0.5
    var selectedSpotId: UUID?
    var selectedRedEyeId: UUID?
    /// Spots whose outline is switched off with the eye in the list (the
    /// spot still heals: a picture that differs from the saved one would lie).
    private(set) var hiddenSpotIds: Set<UUID> = []
    var showsSpotPins = true
    /// Visualize Spots: the photo as an edge map where dust shows white.
    var visualizesSpots = false { didSet { updateSpotMap() } }
    var spotThreshold = 0.5 { didSet { updateSpotMap() } }
    private(set) var spotMap: CGImage?
    /// "No other source found", "No red eyes found": said under the list.
    private(set) var healNote: String?
    @ObservationIgnored private var offeredSources: [UUID: [NormalizedPoint]] = [:]
    /// A New Source is being worked out: a second press waits for it.
    private(set) var isFindingSource = false
    @ObservationIgnored private var spotMapTask: Task<Void, Never>?

    var selectedSpot: PhotoHealingSpot? { recipe.healing.first { $0.id == selectedSpotId } }
    var selectedRedEye: PhotoRedEyeSpot? { recipe.redEyes.first { $0.id == selectedRedEyeId } }

    /// The cropped frame's short edge in the original's pixels: Size reads in these.
    var healShortEdgePixels: Double {
        guard let editing = cropEditing else { return 1000 }
        let size = editing.pixelSize(of: recipe.crop.rect)
        return Double(max(1, min(size.width, size.height)))
    }

    /// Width over height of the frame the spots sit on (the cropped photo).
    var healAspect: Double {
        guard let preview, preview.height > 0 else { return 1.5 }
        return Double(preview.width) / Double(preview.height)
    }

    func setHealMode(_ mode: HealMode) {
        healMode = mode
        healNote = nil
        if let spotMode = mode.spotMode, let id = selectedSpotId {
            updateSpot(id, inOneStep: true) { $0.mode = spotMode }
        }
    }

    /// Size, Feather, Opacity, Pupil, Darken: the next spot's, and the selected one's.
    func setHealValue(_ key: ReferenceWritableKeyPath<MacEditorModel, Double>, _ value: Double, inOneStep: Bool) {
        self[keyPath: key] = value
        switch key {
        case \MacEditorModel.healRadius: if let id = selectedSpotId { updateSpot(id, inOneStep: inOneStep) { $0.radius = value } }
        case \MacEditorModel.healFeather: if let id = selectedSpotId { updateSpot(id, inOneStep: inOneStep) { $0.feather = value } }
        case \MacEditorModel.healOpacity: if let id = selectedSpotId { updateSpot(id, inOneStep: inOneStep) { $0.opacity = value } }
        case \MacEditorModel.redEyePupil: if let id = selectedRedEyeId { updateRedEye(id, inOneStep: inOneStep) { $0.pupilSize = value } }
        case \MacEditorModel.redEyeDarken: if let id = selectedRedEyeId { updateRedEye(id, inOneStep: inOneStep) { $0.darken = value } }
        default: break
        }
    }

    /// A click on the photo: a spot filled from beside it, selected.
    func addSpot(at center: NormalizedPoint) {
        guard let mode = healMode.spotMode else { return }
        let spot = PhotoHealingSpot(
            mode: mode, center: center,
            source: PhotoHealingSpot.suggestedSource(for: center, radius: healRadius, aspectRatio: healAspect),
            radius: healRadius, feather: healFeather, opacity: healOpacity)
        apply { $0.healing.append(spot) }
        selectedSpotId = spot.id
        healNote = nil
    }

    /// A drag over the photo: a brush-stroke spot along it (points 0…1 over
    /// the cropped frame), thinned to one point every half radius.
    func addStroke(through points: [NormalizedPoint]) {
        guard let mode = healMode.spotMode else { return }
        let aspect = healAspect
        let shortOverWidth = aspect >= 1 ? 1 / aspect : 1, shortOverHeight = aspect >= 1 ? 1 : aspect
        var thinned: [NormalizedPoint] = []
        for point in points {
            if let last = thinned.last {
                let dx = (point.x - last.x) / shortOverWidth, dy = (point.y - last.y) / shortOverHeight
                guard (dx * dx + dy * dy).squareRoot() >= healRadius / 2 else { continue }
            }
            thinned.append(point)
        }
        if let last = points.last, thinned.last != last { thinned.append(last) }
        // At most 128 points, taken evenly along the whole stroke — never its first part only.
        if thinned.count > 128 {
            let step = Double(thinned.count - 1) / 127
            thinned = (0..<128).map { thinned[min(thinned.count - 1, Int((Double($0) * step).rounded()))] }
        }
        guard let spot = PhotoHealingSpot.stroke(through: thinned, mode: mode, radius: healRadius,
                                                  feather: healFeather, opacity: healOpacity, aspectRatio: aspect) else { return }
        apply { $0.healing.append(spot) }
        selectedSpotId = spot.id
        healNote = nil
    }

    func selectSpot(_ id: UUID?) {
        selectedSpotId = id
        healNote = nil
        guard let spot = selectedSpot else { return }
        // The sliders follow the spot, so they say what it is.
        healMode = spot.mode == .heal ? .heal : .clone
        healRadius = spot.radius
        healFeather = spot.feather
        healOpacity = spot.opacity
    }

    func selectRedEye(_ id: UUID?) {
        selectedRedEyeId = id
        guard let eye = selectedRedEye else { return }
        redEyePupil = eye.pupilSize
        redEyeDarken = eye.darken
    }

    /// One spot changed: a drag step, or one undo step.
    func updateSpot(_ id: UUID, inOneStep: Bool = false, _ body: @escaping (inout PhotoHealingSpot) -> Void) {
        let update: (inout PhotoEditRecipe) -> Void = { recipe in
            if let index = recipe.healing.firstIndex(where: { $0.id == id }) { body(&recipe.healing[index]) }
        }
        if inOneStep { apply(update) } else { change(update) }
    }

    func updateRedEye(_ id: UUID, inOneStep: Bool = false, _ body: @escaping (inout PhotoRedEyeSpot) -> Void) {
        let update: (inout PhotoEditRecipe) -> Void = { recipe in
            if let index = recipe.redEyes.firstIndex(where: { $0.id == id }) { body(&recipe.redEyes[index]) }
        }
        if inOneStep { apply(update) } else { change(update) }
    }

    func deleteSelectedSpot() {
        if healMode == .redEye {
            guard let id = selectedRedEyeId else { return }
            apply { $0.redEyes.removeAll { $0.id == id } }
            selectedRedEyeId = nil
        } else {
            guard let id = selectedSpotId else { return }
            apply { $0.healing.removeAll { $0.id == id } }
            hiddenSpotIds.remove(id)
            selectedSpotId = nil
        }
    }

    /// Clear All…, confirmed: the list on show (spots, or red eyes), one undo step.
    func clearAllSpots() {
        if healMode == .redEye {
            apply { $0.redEyes = [] }
            selectedRedEyeId = nil
        } else {
            apply { $0.healing = [] }
            selectedSpotId = nil
            hiddenSpotIds = []
        }
    }

    func toggleHidden(_ id: UUID) {
        if hiddenSpotIds.contains(id) { hiddenSpotIds.remove(id) } else { hiddenSpotIds.insert(id) }
    }

    /// New Source: the selected spot's source moves to the next best place
    /// around it, never back to one already offered. Scored off the main actor.
    func findNewSource() {
        guard let id = selectedSpotId, let spot = selectedSpot else { return }
        guard let image = cleanImage else { healNote = Self.stillLoadingNote; return }
        guard !isFindingSource else { return }
        var offered = offeredSources[id] ?? []
        if !offered.contains(spot.source) { offered.append(spot.source) }
        isFindingSource = true
        let box = ImageBox(image)
        let generation = self.generation
        let seen = offered
        Task { [weak self] in
            let next: NormalizedPoint? = await Task.detached(priority: .userInitiated) {
                guard let picture = HealingSourceFinder.Picture(box.image) else { return nil }
                let aspect = Double(picture.width) / Double(picture.height)
                let shortOverWidth = aspect >= 1 ? 1 / aspect : 1, shortOverHeight = aspect >= 1 ? 1 : aspect
                return HealingSourceFinder.candidates(for: spot, in: picture).first { point in
                    seen.allSatisfy { other in
                        let dx = (point.x - other.x) / shortOverWidth, dy = (point.y - other.y) / shortOverHeight
                        return (dx * dx + dy * dy).squareRoot() >= spot.radius
                    }
                }
            }.value
            guard let self else { return }
            self.isFindingSource = false
            guard generation == self.generation else { return }
            // The spot moved or changed while the places were scored: that answer was for the old one.
            guard let now = self.recipe.healing.first(where: { $0.id == id }),
                  now.center == spot.center, now.radius == spot.radius, now.stroke == spot.stroke else {
                self.healNote = String(localized: "The spot changed while looking — try New Source again.", comment: "Mac editor heal: a stale New Source")
                return
            }
            guard let next else {
                self.healNote = String(localized: "No other source found for this spot.", comment: "Mac editor heal: New Source found nothing")
                return
            }
            self.offeredSources[id] = seen + [next]
            self.updateSpot(id, inOneStep: true) { $0.source = next }
        }
    }

    /// Red Eye: a click makes an eye on the pupil Vision finds near it (or
    /// right there); Fix Red Eye does every red pupil at once.
    private static var stillLoadingNote: String {
        String(localized: "The photo is still loading — try again in a moment.", comment: "Mac editor heal: nothing to read yet")
    }

    /// Fix Red Eye or a click on a pupil is being worked out.
    private(set) var isLocatingEyes = false

    func addRedEye(at point: NormalizedPoint) {
        // A click on an eye already there picks it, rather than stacking a second.
        let aspect0 = healAspect
        let shortOverWidth0 = aspect0 >= 1 ? 1 / aspect0 : 1, shortOverHeight0 = aspect0 >= 1 ? 1 : aspect0
        if let existing = recipe.redEyes.first(where: { eye in
            let dx = (eye.center.x - point.x) / shortOverWidth0, dy = (eye.center.y - point.y) / shortOverHeight0
            return (dx * dx + dy * dy).squareRoot() <= eye.radius
        }) {
            selectRedEye(existing.id)
            return
        }
        guard !isLocatingEyes else { return }
        guard let image = cleanImage else { healNote = Self.stillLoadingNote; return }
        isLocatingEyes = true
        let box = ImageBox(image), aspect = healAspect, pupil = redEyePupil, darken = redEyeDarken, generation = self.generation
        Task { [weak self] in
            let pupils = await Task.detached(priority: .userInitiated) { RedEyeLocator.pupils(in: box.image) }.value
            guard let self else { return }
            self.isLocatingEyes = false
            guard generation == self.generation else { return }
            var eye = RedEyeLocator.spot(forTapAt: point, pupils: pupils, aspect: aspect)
            eye.pupilSize = pupil
            eye.darken = darken
            self.apply { $0.redEyes.append(eye) }
            self.selectedRedEyeId = eye.id
            self.healNote = nil
        }
    }

    func fixRedEyes() {
        guard !isLocatingEyes else { return }
        guard let image = cleanImage else { healNote = Self.stillLoadingNote; return }
        isLocatingEyes = true
        let box = ImageBox(image), aspect = healAspect, pupil = redEyePupil, darken = redEyeDarken, generation = self.generation
        Task { [weak self] in
            let red: [RedEyeLocator.Pupil] = await Task.detached(priority: .userInitiated) {
                guard let picture = HealingSourceFinder.Picture(box.image, side: 1024) else { return [] }
                return RedEyeLocator.redPupils(RedEyeLocator.pupils(in: box.image), in: picture)
            }.value
            guard let self else { return }
            self.isLocatingEyes = false
            guard generation == self.generation else { return }
            let shortOverWidth = aspect >= 1 ? 1 / aspect : 1, shortOverHeight = aspect >= 1 ? 1 : aspect
            let fresh = red.filter { found in
                !self.recipe.redEyes.contains { eye in
                    let dx = (eye.center.x - found.center.x) / shortOverWidth, dy = (eye.center.y - found.center.y) / shortOverHeight
                    return (dx * dx + dy * dy).squareRoot() <= eye.radius
                }
            }
            guard !fresh.isEmpty else {
                self.healNote = String(localized: "No red eyes found.", comment: "Mac editor heal: Fix Red Eye found nothing")
                return
            }
            var eyes: [PhotoRedEyeSpot] = []
            for found in fresh {
                var eye = RedEyeLocator.spot(forTapAt: found.center, pupils: [found], aspect: aspect)
                eye.pupilSize = pupil
                eye.darken = darken
                eyes.append(eye)
            }
            self.apply { $0.redEyes.append(contentsOf: eyes) }
            self.selectRedEye(eyes.last?.id)
            self.healNote = nil
        }
    }

    nonisolated private static let spotMapContext = CIContext(options: [.cacheIntermediates: false])

    /// The edge map for Visualize Spots, made off the main actor from the frame shown.
    private func updateSpotMap() {
        spotMapTask?.cancel()
        guard visualizesSpots, let image = cleanImage else { spotMap = nil; return }
        let box = ImageBox(image), threshold = spotThreshold, generation = self.generation
        spotMapTask = Task { [weak self] in
            // A Threshold drag asks every tick: only the last one is drawn.
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let map = await Task.detached(priority: .userInitiated) { () -> ImageBox? in
                let map = SpotVisualizer.map(of: CIImage(cgImage: box.image), threshold: threshold)
                return Self.spotMapContext.createCGImage(map, from: map.extent).map(ImageBox.init)
            }.value
            guard let self, generation == self.generation, self.visualizesSpots, self.spotThreshold == threshold else { return }
            self.spotMap = map?.image
        }
    }

    // MARK: Crop (FS-18.03 §1b)

    /// The crop's arithmetic for the photo open, at the recipe's angle.
    var cropEditing: CropFrameEditing? {
        guard let source else { return nil }
        return Self.cropEditing(source, recipe.crop)
    }

    private static func cropEditing(_ source: PhotoRenderSourceInfo, _ crop: PhotoCropRecipe) -> CropFrameEditing {
        CropFrameEditing(
            photoSize: CropFrameEditing.photoSize(pixelWidth: source.pixelWidth, pixelHeight: source.pixelHeight,
                                                  orientation: source.orientation, quarterTurns: crop.quarterTurns),
            degrees: crop.straightenDegrees)
    }

    /// A handle dragged by `dx`, `dy` (normalized) from where the drag began.
    func dragCrop(_ handle: CropFrameEditing.Handle, from start: NormalizedRect, dx: Double, dy: Double) {
        guard let editing = cropEditing else { return }
        let ratio = editing.ratio(of: recipe.crop.aspect)
        straightenBase = nil
        change { $0.crop.rect = editing.dragged(start, handle: handle, dx: dx, dy: dy, ratio: ratio) }
    }

    /// The lock: on holds the last ratio chosen (the photo's own at first),
    /// off lets the frame go free.
    @ObservationIgnored private var lastLockedAspect = CropAspect.original
    var isAspectLocked: Bool { recipe.crop.aspect != .free }

    /// Aspect ▾: the frame takes the ratio about its centre, keeping its area.
    func chooseAspect(_ aspect: CropAspect) {
        guard let editing = cropEditing else { return }
        straightenBase = nil
        apply { recipe in
            recipe.crop.aspect = aspect
            if let ratio = editing.ratio(of: aspect) { recipe.crop.rect = editing.reshaped(recipe.crop.rect, toRatio: ratio) }
        }
        if aspect != .free { lastLockedAspect = aspect }
    }

    /// Locking a free frame holds the ratio it has, when that ratio has a
    /// name; otherwise the last one chosen.
    func toggleAspectLock() {
        guard !isAspectLocked else { chooseAspect(.free); return }
        if let editing = cropEditing {
            let rect = recipe.crop.rect
            let ratio = rect.width * Double(editing.frameSize.width) / max(1, rect.height * Double(editing.frameSize.height))
            if let preset = CropFrameEditing.preset(matching: ratio) { chooseAspect(preset); return }
            if abs(ratio - editing.photoAspect) / editing.photoAspect < 0.01 { chooseAspect(.original); return }
        }
        chooseAspect(lastLockedAspect)
    }

    /// ⇅: the same ratio on its other side; nil when there is none (1:1).
    var swappedAspect: CropAspect? {
        let aspect = recipe.crop.aspect
        if aspect == .free { return .free }
        if aspect == .original, let editing = cropEditing {
            // A square photo's own ratio has no other side.
            guard abs(editing.photoAspect - 1) > 0.01 else { return nil }
            return CropFrameEditing.preset(matching: 1 / editing.photoAspect)
        }
        return aspect.swapped
    }

    func swapAspect() {
        guard let editing = cropEditing, let swapped = swappedAspect else { return }
        if swapped == .free {
            // A free frame turns on its centre: its pixel width becomes its height.
            let rect = recipe.crop.rect
            let ratio = (rect.height * Double(editing.frameSize.height)) / max(1, rect.width * Double(editing.frameSize.width))
            apply { $0.crop.rect = editing.reshaped(rect, toRatio: ratio) }
        } else {
            chooseAspect(swapped)
        }
    }

    /// Rotate Left / Right: the photo a quarter turn, the frame with it.
    func turn(clockwise: Bool) {
        straightenBase = nil
        // The same turn as Image › Rotate in the grid (`PhotoRotation`, AC-20).
        apply { recipe in recipe = PhotoRotation.rotated(recipe, clockwise ? .clockwise : .counterclockwise) }
        if let swapped = lastLockedAspect.swapped { lastLockedAspect = swapped }
    }

    /// Flip Horizontal / Vertical: the frame mirrored with the photo.
    func flip(vertically: Bool) {
        straightenBase = nil
        apply { recipe in
            recipe.crop.flippedHorizontally.toggle()
            // The flip runs before the angle: mirrored, a tilt to the left is
            // one to the right, or the horizon the user levelled tips twice over.
            recipe.crop.straightenDegrees = -recipe.crop.straightenDegrees
            if vertically {
                // A half turn and a mirror: the photo upside down, not round.
                recipe.crop.quarterTurns = (recipe.crop.quarterTurns + 2) % 4
                recipe.crop.rect = CropFrameEditing.mirroredVertically(recipe.crop.rect)
            } else {
                recipe.crop.rect = CropFrameEditing.mirroredHorizontally(recipe.crop.rect)
            }
        }
    }

    /// Crop ↺: the whole photo, unturned and unmirrored, free; the angle stays.
    func resetCrop() {
        guard let source else { return }
        straightenBase = nil
        apply { recipe in
            let degrees = recipe.crop.straightenDegrees
            recipe.crop = .identity
            recipe.crop.straightenDegrees = degrees
            recipe.crop.rect = Self.cropEditing(source, recipe.crop).fitted(.full)
        }
    }

    /// The angle, with the frame kept on the photo — fitted from where the
    /// frame was when the drag began, so turning back regrows it.
    func straighten(to degrees: Double, inOneStep: Bool = false) {
        guard let source else { return }
        let clamped = min(45, max(-45, degrees))
        let base = straightenBase ?? (dragBase ?? recipe).crop.rect
        straightenBase = base
        let body: (inout PhotoEditRecipe) -> Void = { recipe in
            recipe.crop.straightenDegrees = clamped
            let editing = Self.cropEditing(source, recipe.crop)
            // A new angle changes the frame's own shape: a locked ratio is
            // laid out again in pixels before the frame is fitted.
            if let ratio = editing.ratio(of: recipe.crop.aspect) {
                recipe.crop.rect = editing.reshaped(base, toRatio: ratio)
            } else {
                recipe.crop.rect = editing.fitted(base)
            }
        }
        if inOneStep { apply(body) } else { change(body) }
        straightenNote = nil
    }

    /// Straighten ↺: level again, the frame back to what fits.
    func resetStraighten() {
        straighten(to: 0, inOneStep: true)
    }

    /// The Straighten Tool's line, let go: the photo turns by what levels it.
    func straighten(byRuler correction: Double) {
        straighten(to: StraightenToolMath.angle(current: recipe.crop.straightenDegrees, adding: correction), inOneStep: true)
        isStraightening = false
    }

    /// Straighten › Auto: Upright's Level pass, written into the angle.
    func autoStraighten() {
        straightenNote = nil
        analyze(.level) { [weak self] suggestion in
            guard let self else { return }
            guard let suggestion, abs(suggestion.rotate) > 0.001 else {
                self.straightenNote = self.analysisReadFailed
                    ? Self.readFailedNote
                    : String(localized: "No level line found in this photo.", comment: "Mac editor: Straighten Auto found nothing")
                return
            }
            // The analysis reads the photo before the flip; the angle turns what is shown.
            let degrees = self.recipe.crop.flippedHorizontally ? -suggestion.rotationDegrees : suggestion.rotationDegrees
            if abs(degrees - self.recipe.crop.straightenDegrees) < 0.05 {
                self.straightenNote = String(localized: "Already level.", comment: "Mac editor: Straighten Auto found the photo level already")
                return
            }
            self.straighten(to: degrees, inOneStep: true)
        }
    }

    /// Upright ▾: Off clears it; the others read the photo once and keep
    /// the solved correction apart from the Geometry sliders. The popup is
    /// off while a pass runs; Off still wins over one in flight.
    func setUpright(_ mode: PhotoUprightMode) {
        uprightNote = nil
        guard mode != .off, let analysisMode = UprightMode(rawValue: mode.rawValue) else {
            // Off stops an Upright pass still reading (an Auto pass runs on).
            if analyzingUpright { analysisToken += 1; analysisTask?.cancel(); isAnalyzing = false; analyzingUpright = false }
            apply { $0.upright = .identity }
            return
        }
        guard !isAnalyzing else { return }
        analyzingUpright = true
        analyze(analysisMode) { [weak self] suggestion in
            guard let self else { return }
            guard let suggestion else {
                self.uprightNote = self.analysisReadFailed
                    ? Self.readFailedNote
                    : String(localized: "No straight lines found in this photo.", comment: "Mac editor: Upright found nothing")
                return
            }
            self.apply { $0.upright.mode = mode; $0.upright.solved = suggestion.transform(for: analysisMode) }
        }
    }

    private static var readFailedNote: String {
        String(localized: "ShotDex couldn't read this photo. Try again.", comment: "Mac editor: Upright or Auto could not render the original")
    }

    /// Which request a pass answers: Off, a new photo or a newer pick drops it.
    @ObservationIgnored private var analysisToken = 0
    /// The last pass had no picture to read (not: found no lines).
    @ObservationIgnored private var analysisReadFailed = false

    /// Upright reads one 1024px bitmap at a time, on its own serial queue —
    /// never a concurrency-pool thread held by a GPU readback — with the
    /// queue as the context's only user.
    nonisolated private static let analysisQueue = DispatchQueue(label: "shotdex.mac.editor.upright", qos: .userInitiated)
    nonisolated private static let analysisContext = CIContext(options: [.useSoftwareRenderer: false])
    @ObservationIgnored private var analysisTask: Task<Void, Never>?

    /// Reads the original (never the edited frame, or a second pass corrects
    /// the first again), off the main actor.
    private func analyze(_ mode: UprightMode, then: @escaping (UprightSuggestion?) -> Void) {
        guard let source, !isAnalyzing else { analyzingUpright = false; return }
        isAnalyzing = true
        analysisToken += 1
        let token = analysisToken
        let generation = self.generation
        let renderer = self.renderer
        let cached = analysisImage.map(ImageBox.init)
        analysisTask = Task { [weak self] in
            var box = cached
            if box == nil, let images = try? await renderer.renderPreviewImages(source: source, recipe: .identity, maximumDimension: 1024) {
                box = ImageBox(images.cleanImage)
            }
            guard !Task.isCancelled else { return }
            let found = box
            let suggestion: UprightSuggestion? = await withCheckedContinuation { continuation in
                Self.analysisQueue.async {
                    continuation.resume(returning: found.flatMap {
                        UprightAnalyzer.analyze(CIImage(cgImage: $0.image), mode: mode, context: Self.analysisContext)
                    })
                }
            }
            guard let self, generation == self.generation, token == self.analysisToken else { return }
            self.isAnalyzing = false
            self.analyzingUpright = false
            if self.analysisImage == nil { self.analysisImage = found?.image }
            self.analysisReadFailed = found == nil
            then(suggestion)
        }
    }

    // MARK: Rendering

    /// The canvas's frame: small while a slider moves, full 90 ms after the
    /// last change. Latest wins: a request made while one renders replaces
    /// any other waiting, and runs when that one is done.
    private func render(interactive: Bool) {
        guard source != nil else { return }
        var drawn = showsBefore ? PhotoEditRecipe.identity : (previewRecipe ?? recipe)
        if tool == .crop {
            // The frame is drawn over the whole straightened photo; masks and
            // layers sit in the cropped frame's space and would land wrong.
            drawn.crop.rect = .full
            drawn.crop.aspect = .free
            drawn.masks = []
            drawn.overlays = []
        }
        // Nothing new to draw (a crop drag while Crop shows the whole photo).
        // Mask: the picked mask in red over the frame shown (never the clean one).
        let overlay = tool == .mask && showsMaskOverlay && !showsBefore && !hidesOverlayWhileAdjusting ? selectedMaskId : nil
        if let last = lastRequested, last.recipe == drawn, last.overlay == overlay, !(last.interactive && !interactive) { return }
        lastRequested = (drawn, interactive, overlay)
        wanted = (drawn, interactive, overlay, previewRecipe != nil && !showsBefore)
        if interactive {
            renderTask?.cancel()
            pump()
        } else {
            renderTask?.cancel()
            renderTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled else { return }
                self?.pump()
            }
        }
    }

    private func pump() {
        guard !isRendering, let next = wanted, let source else { return }
        wanted = nil
        isRendering = true
        let generation = self.generation
        let renderer = self.renderer
        Task { [weak self] in
            let images = try? await (next.interactive
                ? renderer.renderInteractivePreviewImages(source: source, recipe: next.recipe, maximumDimension: 1000, cachesBase: true,
                                                          showsMaskOverlay: next.overlay != nil, selectedMaskID: next.overlay)
                : renderer.renderPreviewImages(source: source, recipe: next.recipe, maximumDimension: 2400,
                                               showsMaskOverlay: next.overlay != nil, selectedMaskID: next.overlay))
            var histogram: PhotoHistogram?
            if let images, !next.interactive { histogram = await renderer.histogram(of: images.cleanImage) }
            guard let self else { return }
            self.isRendering = false
            if generation == self.generation {
                if let images {
                    self.renderFailed = false
                    self.preview = images.displayImage
                    // A look under the pointer is only shown: the eyedropper, Heal and the
                    // spot map keep reading the photo as it really is.
                    if !next.isPreview { self.cleanImage = images.cleanImage }
                    if self.visualizesSpots, !next.interactive { self.updateSpotMap() }
                    if !next.interactive {
                        self.refreshMaskThumbnails()
                        if !next.recipe.masks.isEmpty {
                            Task { [weak self] in
                                let resolved = await renderer.resolvedAutomaticMaskComponentIDs()
                                let empty = await renderer.emptyAutomaticMaskComponentIDs()
                                guard let self, generation == self.generation else { return }
                                self.resolvedAutoAreas = resolved
                                self.emptyAutoAreas = empty
                            }
                        }
                    }
                    if let histogram { self.histogram = histogram; self.updateClipping() }
                } else if self.wanted == nil {
                    // The last good frame stays; Undo or another change renders again.
                    self.renderFailed = true
                    // Asking again for the same picture must draw, not be skipped.
                    self.lastRequested = nil
                }
            }
            self.pump()
        }
    }

    /// The red/blue clipped pixels over the photo, made off the main actor.
    private func updateClipping() {
        guard showsHighlightClipping || showsShadowClipping, let image = cleanImage else { clipping = nil; return }
        let highlights = showsHighlightClipping, shadows = showsShadowClipping
        let box = ImageBox(image)
        let generation = self.generation
        Task { [weak self] in
            let overlay = await Task.detached(priority: .userInitiated) {
                ClippingOverlay.make(from: box.image, highlights: highlights, shadows: shadows).map(ImageBox.init)
            }.value
            guard let self, generation == self.generation else { return }
            self.clipping = overlay?.image
        }
    }

    // MARK: Saving (D16)

    /// File photos save on their own 400 ms after the last change.
    private func scheduleSave() {
        saveTask?.cancel()
        if holdsWrites { hold(); return }
        saveState = recipe == savedRecipe ? (recipe == .identity ? .unchanged : .saved) : .saving
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    /// Leaving the photo or the editor: what is pending is written now —
    /// a failed save is tried again here too.
    func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        if holdsWrites { hold(); return }
        guard recipe != savedRecipe else { return }
        write(recipe, id: currentId)
    }

    /// ⌘Q's gate: once `flushNow` wrote the newest recipe, a write queued
    /// behind an older one finds it closed. Taken around each library write,
    /// so the check and the write are one step.
    private let quitGate = MacEditSave.QuitGate()

    /// ⌘Q: the write cannot wait for a task the app will not run.
    func flushNow() {
        saveTask?.cancel()
        saveTask = nil
        // Held for ShotDex Unlock: ⌘Q does not write it either (FS-27 §5) —
        // Quit asked first (`hasHeldEditsAnywhere`). Back to the original is written.
        if holdsWrites, recipe != .identity { hold(); return }
        heldDrafts[currentId] = nil
        Self.parkedHeld[currentId] = nil
        // A write still in flight may hold an older recipe than the one on screen.
        let pendingDiffers = written[currentId].map { $0 != recipe } ?? false
        guard recipe != savedRecipe || pendingDiffers else { return }
        let save = MacEditSave(database: dependencies.database, sidecars: dependencies.sidecarQueue, gate: quitGate)
        guard save.writeNowAndClose(recipe, photoId: currentId) else { return }
        savedRecipe = recipe
    }

    /// "Couldn't Save", clicked: the photo open is written again.
    func retrySave() {
        if holdsWrites { hold(); return }
        write(recipe, id: currentId)
    }

    // MARK: ShotDex Unlock (FS-27 §5, row 29f)

    /// Saving from this editor opens the Unlock sheet now: the lock dot on
    /// Done, the pill, "Not Saved". Never while the purchase is read.
    var savingNeedsUnlock: Bool { gateSession.savingNeedsUnlock(now: dependencies.access.state) }

    /// Writes wait: the week is over and nothing was bought — or the
    /// purchase is still being read, which must not write either. They go
    /// out as soon as the state turns allowed (`accessChanged`).
    var sessionHoldsWrites: Bool { gateSession.holdsWrites(now: dependencies.access.state) }

    /// A file photo's recipe is its saved edit (row + `.xmp`): not written
    /// while saving needs the purchase. A Photos picture's row is only the
    /// draft Done reads back, so it is still written — nothing reaches
    /// Photos until Done.
    var holdsWrites: Bool { !isPhotosLibrary && sessionHoldsWrites }

    /// Leaving writes into Photos first (Done) — not while Done needs the
    /// purchase: the draft row keeps the edit, and it comes back with Done
    /// lit the next time the picture is opened.
    var donesOnLeave: Bool { needsDone && !sessionHoldsWrites }

    /// Edits held here, or parked by an editor whose window closed.
    var hasHeldEdits: Bool { !heldDrafts.isEmpty }

    /// Held edits of editors whose window closed, by photo, for this run of
    /// the app: an editor opened on the photo again takes them back; Quit asks.
    @ObservationIgnored static var parkedHeld: [String: PhotoEditRecipe] = [:]
    /// Parked photos edited on the JPEG of a RAW + JPEG pair (the mark `write` sets).
    @ObservationIgnored static var parkedTwins: Set<String> = []
    /// How a parked edit is written once allowed: the library and sidecars it came from.
    @ObservationIgnored static var parkedSave: MacEditSave?

    /// Saving became allowed (bought, or the purchase read) with no editor
    /// open on them: parked edits are written by id. A failed write stays parked.
    static func writeParked() async {
        guard let save = parkedSave else { return }
        for (id, recipe) in parkedHeld {
            if parkedTwins.contains(id) {
                if recipe.isIdentity { MacEditingDefaults.unmarkTwinEdited(id) } else { MacEditingDefaults.markTwinEdited(id) }
            }
            guard await save.write(recipe, photoId: id), parkedHeld[id] == recipe else { continue }
            parkedHeld[id] = nil
            parkedTwins.remove(id)
        }
    }

    /// Quit, saving allowed: parked edits written before the app goes. True when none is left.
    static func writeParkedNow() -> Bool {
        guard let save = parkedSave else { return parkedHeld.isEmpty }
        for (id, recipe) in parkedHeld {
            if parkedTwins.contains(id) {
                if recipe.isIdentity { MacEditingDefaults.unmarkTwinEdited(id) } else { MacEditingDefaults.markTwinEdited(id) }
            }
            if save.writeNow(recipe, photoId: id) {
                parkedHeld[id] = nil
                parkedTwins.remove(id)
            }
        }
        return parkedHeld.isEmpty
    }

    /// Editors (and closed windows) with edits held for ShotDex Unlock: Quit asks first.
    static var hasHeldEditsAnywhere: Bool { !parkedHeld.isEmpty || live.allObjects.contains(where: \.hasHeldEdits) }
    static var editorsWithHeldEdits: [MacEditorModel] { live.allObjects.filter(\.hasHeldEdits) }

    /// Quit's Discard Changes: every held edit goes.
    static func discardAllHeld() {
        parkedHeld = [:]
        for editor in live.allObjects { editor.dropHeld() }
    }

    /// The edit on screen kept, not written. Back to the original (an
    /// identity recipe) is free (FS-27 §3.1 Revert to Original): written.
    private func hold() {
        if recipe == savedRecipe {
            heldDrafts[currentId] = nil
            saveState = recipe == .identity ? .unchanged : .saved
        } else if recipe == .identity {
            heldDrafts[currentId] = nil
            Self.parkedHeld[currentId] = nil
            write(recipe, id: currentId)
        } else {
            heldDrafts[currentId] = recipe
            saveState = .held
        }
    }

    /// The purchase came through (or was read): every held edit is written.
    /// Only photos held — the photo on screen only once it has loaded, with
    /// what it shows now (an opening under way must not take another
    /// photo's recipe under its id).
    func writeHeld() {
        guard !sessionHoldsWrites else { return }
        var held = heldDrafts
        let currentHeld = held.removeValue(forKey: currentId)
        heldDrafts = currentHeld == nil || load == .ready ? [:] : [currentId: currentHeld!]
        for id in held.keys { Self.parkedHeld[id] = nil }
        for (id, recipe) in held { write(recipe, id: id, keepsHeldOnFailure: true) }
        guard currentHeld != nil, load == .ready else { return }
        Self.parkedHeld[currentId] = nil
        if recipe != savedRecipe {
            write(recipe, id: currentId, keepsHeldOnFailure: true)
        } else {
            saveState = recipe == .identity ? .unchanged : .saved
        }
    }

    /// The access state changed (and once when the page appears): the
    /// session keeps an allowed state, held edits go out, and the pill goes
    /// up once the first time saving would need the purchase.
    func accessChanged(_ state: AccessState) {
        gateSession.observe(state)
        if !sessionHoldsWrites, hasHeldEdits { writeHeld() }
        guard EditorUnlockPill.shows(session: gateSession, state: state, alreadyShown: hasShownUnlockPill) else { return }
        hasShownUnlockPill = true
        showsUnlockPill = true
        Task { [weak self] in
            try? await Task.sleep(for: EditorUnlockPill.duration)
            self?.showsUnlockPill = false
        }
    }

    /// A paid output of this editor: run now, or the Unlock sheet with
    /// `work` as what runs after the purchase.
    func runPaid(_ action: PaidAction, work: @escaping @MainActor () async -> Void) {
        let session = gateSession
        Task { [weak self] in
            guard let self else { return }
            await self.dependencies.access.runPaid(action, session: session, present: { [weak self] in self?.unlockRequest = $0 },
                                                   work: work)
        }
    }

    /// "Not Saved" clicked, the leave alert's or Quit's Unlock: the Unlock
    /// sheet, then the held edits written — and, from the leave alert, the
    /// way out it was asked for. Closing the sheet without buying keeps
    /// both here.
    func unlockToSave(thenLeave: Bool = false) {
        let leave = thenLeave ? pendingHeldLeave : nil
        // The leave travels with the purchase; the alert's copy goes when the sheet closes.
        pendingHeldLeave = nil
        runPaid(.editorSave) { [weak self] in
            guard let self else { return }
            self.writeHeld()
            guard let leave, !self.hasHeldEdits else { return }
            leave()
        }
    }

    /// Leaving with edits held: Discard Changes drops them and leaves.
    func discardHeldAndLeave() {
        dropHeld()
        let leave = pendingHeldLeave
        pendingHeldLeave = nil
        leave?()
    }

    private func dropHeld() {
        for id in heldDrafts.keys { Self.parkedHeld[id] = nil }
        heldDrafts = [:]
        guard saveState == .held else { return }
        recipe = savedRecipe
        saveState = savedRecipe == .identity ? .unchanged : .saved
        render(interactive: false)
    }

    /// The window closed under held edits: kept for this run of the app.
    func parkHeld() {
        flushSave()
        guard !heldDrafts.isEmpty else { return }
        Self.parkedHeld.merge(heldDrafts) { _, new in new }
        Self.parkedTwins.formUnion(Set(heldDrafts.keys).intersection(twinIds))
        Self.parkedSave = MacEditSave(database: dependencies.database, sidecars: dependencies.sidecarQueue)
        heldDrafts = [:]
    }

    private func save() async {
        saveTask = nil
        if holdsWrites { hold(); return }
        guard recipe != savedRecipe else { return }
        write(recipe, id: currentId)
    }

    /// One write after the other, in the order asked.
    /// `keepsHeldOnFailure`: a held edit written after a purchase goes back
    /// to being held when the write fails, not lost.
    private func write(_ recipe: PhotoEditRecipe, id: String, keepsHeldOnFailure: Bool = false) {
        // An edit made on the JPEG of a pair stays on the JPEG.
        if twinIds.contains(id) {
            // Edited on the JPEG: kept on it; reverted to nothing: the setting decides again.
            if recipe.isIdentity { MacEditingDefaults.unmarkTwinEdited(id) } else { MacEditingDefaults.markTwinEdited(id) }
        }
        let save = MacEditSave(database: dependencies.database, sidecars: dependencies.sidecarQueue, gate: quitGate)
        written[id] = recipe
        // Another photo's write (a held edit going out) says nothing about the one on screen.
        if id == currentId { saveState = .saving }
        let previous = writeTask
        writeTask = Task { [weak self] in
            await previous?.value
            // The row, then the sidecar that carries the recipe on to the folder (FS-19).
            let ok = await save.write(recipe, photoId: id)
            guard let self else { return }
            if ok {
                if self.heldDrafts[id] == recipe { self.heldDrafts[id] = nil }
                if recipe == .identity { self.editedIds.remove(id) } else { self.editedIds.insert(id) }
                self.failedIds.remove(id)
                // The grid and viewer draw the turn before the edit renders (AC-20).
                self.dependencies.rotations.refresh(id, database: self.dependencies.database)
            } else {
                self.failedIds.insert(id)
                if self.written[id] == recipe { self.written[id] = nil }
                if keepsHeldOnFailure, self.heldDrafts[id] == nil { self.heldDrafts[id] = recipe }
            }
            guard id == self.currentId else { return }
            if ok { self.savedRecipe = recipe }
            self.saveState = MacEditSave.state(ok: ok, written: recipe, current: self.recipe)
        }
    }
}

/// Reads pixels off the shown frame for the eyedropper and its loupe.
enum MacColorSampler {
    /// `side`×`side` pixels around `point` (normalized), row by row from the
    /// top, as 0…1 sRGB; fewer at the photo's edge.
    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)

    static func pixels(in image: CGImage, at point: NormalizedPoint, side: Int)
        -> (pixels: [SIMD3<Double>], width: Int, pointer: (column: Int, row: Int))? {
        // The pixel under the pointer, kept inside the image (x = 1 is the last column).
        let px = min(image.width - 1, max(0, Int((point.x * Double(image.width)).rounded(.down))))
        let py = min(image.height - 1, max(0, Int((point.y * Double(image.height)).rounded(.down))))
        let rect = CGRect(x: px - side / 2, y: py - side / 2, width: side, height: side)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !rect.isEmpty, let crop = image.cropping(to: rect) else { return nil }
        let width = crop.width, height = crop.height
        guard let space = srgb else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        // The context writes into the buffer only while the buffer is lent to it.
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let pixels = (0..<(width * height)).map { i in
            SIMD3(Double(bytes[i * 4]) / 255, Double(bytes[i * 4 + 1]) / 255, Double(bytes[i * 4 + 2]) / 255)
        }
        return (pixels, width, (px - Int(rect.minX), py - Int(rect.minY)))
    }

    /// The pixel under `point`.
    static func color(in image: CGImage, at point: NormalizedPoint) -> SIMD3<Double>? {
        pixels(in: image, at: point, side: 1)?.pixels.first
    }

    /// "#6E8FA8".
    static func hex(_ rgb: SIMD3<Double>) -> String {
        String(format: "#%02X%02X%02X", Int((rgb.x * 255).rounded()), Int((rgb.y * 255).rounded()), Int((rgb.z * 255).rounded()))
    }
}

/// A rendered frame handed across a detached task or queue: `CGImage` is an
/// immutable CF type, never changed after it is made — that is the guard.
private struct ImageBox: @unchecked Sendable {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}


extension MacEditSave {
    /// The editor toolbar's word once a write of `written` came back `ok`,
    /// with `current` on screen by then: "Edited · Saved" for an edit,
    /// nothing for a photo back at its original, "Saving…" while a newer
    /// change still waits, "Couldn't Save" for a failed write.
    static func state(ok: Bool, written: PhotoEditRecipe, current: PhotoEditRecipe) -> MacEditorModel.SaveState {
        guard ok else { return .failed }
        guard current == written else { return .saving }
        return written == .identity ? .unchanged : .saved
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
