import ImageIO
import Photos
import ShotDexKit
import SwiftUI
import UniformTypeIdentifiers

/// The state behind a Focus Stack or Stack Exposures screen: frames loaded
/// once, the preview for the mode in hand, and the save that turns it into a
/// new photo. The screen only draws it.
@MainActor
@Observable
final class PhotoStackModel {
    /// What went wrong, and when. The phase decides the alert title: a preview
    /// that failed has nothing to save yet, so it must not say "Couldn't Save".
    enum Failure: Equatable {
        case load(String)
        case save(String)

        var title: String {
            switch self {
            case .load: String(localized: "Couldn't Load Photos", comment: "Alert title: the frames for a stack could not be loaded or combined for the preview")
            case .save: String(localized: "Couldn't Save", comment: "Alert title: the combined photo could not be rendered or saved")
            }
        }

        var message: String {
            switch self {
            case .load(let text), .save(let text): text
            }
        }
    }

    let purpose: CombinePurpose
    /// Library photos, or server copies on this device (FS-17.06 §5b).
    let photos: [PhotoEditOrigin]
    /// Set for server photos: Save writes the combine into it and hands the
    /// file to the export sheet instead of Photos.
    let serverWorkDirectory: URL?
    /// The saved combine of a server run, waiting for the export sheet.
    var composedFile: URL?

    var mode: PhotoStackMode {
        didSet { if mode != oldValue { renderPreview() } }
    }
    /// Method, Radius and Smoothing of a focus stack. Picking a method resets
    /// the two sliders to that method's starting values (FS-01.10 §3).
    var focusOptions = FocusStackOptions.standard {
        didSet { if focusOptions != oldValue { renderPreview() } }
    }
    /// Deghost and Strength of an HDR merge (FS-01.11 §3). A change re-merges
    /// the frames already lined up; nothing is read again.
    var hdrOptions = HDROptions.standard {
        didSet { if hdrOptions != oldValue { renderPreview() } }
    }
    /// The HDR series behind the screen; nil for the other purposes.
    private(set) var hdr: HDRMergeSession?
    private(set) var preview: UIImage?
    private(set) var isWorking = false {
        didSet { if !isWorking { progressFraction = nil } }
    }
    /// The long steps that lock the screen behind the progress card: frames
    /// loading (and the first line-up), and the full-resolution save or merge.
    /// Nil while only the preview re-renders — a slider nudge must not flash
    /// a modal card over the stage.
    enum BlockingStep: Equatable { case loading, saving }
    private(set) var blockingStep: BlockingStep?
    private(set) var statusText: String? {
        // A new phase starts without a bar until it reports one.
        didSet { if statusText != oldValue { progressFraction = nil } }
    }
    /// How far the step in `statusText` has got, 0…1, when it can say —
    /// loading frame k of n, the full-resolution stack or merge. Nil for a
    /// step with no measure (a preview render, the write to Photos): the
    /// progress card shows a spinner then.
    private(set) var progressFraction: Double?
    /// Open while a full-resolution stack or merge reports progress; a
    /// report that arrives after it closed (hopping to the main actor behind
    /// "Saving…") is dropped instead of putting the old step back.
    @ObservationIgnored private var acceptsProgress = false
    var failure: Failure?
    /// The frames loaded but would not line up — a focus stack or HDR of
    /// photos that are not one bracket. Not an alert: the photos did load, so
    /// "Couldn't Load Photos" was wrong, and an alert left a black stage with
    /// live controls behind it. The stage says it and offers other photos.
    private(set) var cannotLineUp = false
    /// Frames the last combine left out because they would not line up
    /// (focus stack only), as indices into `loadedPhotos`.
    private(set) var excludedFrames: [Int] = []
    /// Photos that could not be loaded — an iCloud-only original with no
    /// network, most often. Said on the panel with a Retry, never dropped
    /// quietly (FS-01.10 §4, AC-12).
    private(set) var missingFrameIDs: Set<String> = []
    /// Frames left out because their shape is not the others' — a portrait
    /// among landscapes, a crop. Stretched onto the rest they smeared a bright
    /// sliver down one edge; out, and said, they cannot.
    private(set) var mismatchedFrameIDs: Set<String> = []
    /// Frames the user took out in the Frames list (FS-01.09 §3b). They stay
    /// loaded, so putting one back costs a re-stack and no read.
    private(set) var leftOutFrameIDs: Set<String> = []
    /// The photo being read while frames load, as an index into `photos`;
    /// nil once loading ends. The Frames list shows it with a spinner.
    private(set) var loadingFrameIndex: Int?
    /// Name and exposure of each frame, from the index (asset id) or the file
    /// name (server copies). Filled by the screen; the model only shows it.
    var frameDetails: [String: StackFrameDetail] = [:]
    /// A frame the user tapped while retouch strokes exist — waiting on
    /// "Clear Retouch?" (FS-01.09 §3b).
    var pendingFrameToggle: String?

    var missingFrameCount: Int { missingFrameIDs.count }
    var mismatchedFrameCount: Int { mismatchedFrameIDs.count }
    /// The assets whose preview did load, in stacking order. Save combines
    /// these and no others, so it saves what the preview showed.
    private(set) var loadedPhotos: [PhotoEditOrigin] = []
    /// Set once the new asset is saved, indexed and visible to the grid.
    private(set) var savedAssetID: String?

    /// Source frames at preview resolution, loaded once and reused for every
    /// mode change — reloading eight originals per picker tap is the difference
    /// between instant and unusable.
    private var previewFrames: [CIImage] = []
    /// Every frame that loaded with the right shape, by photo id — the ones
    /// the user left out too, so the Frames list can put them back.
    private var loadedFrames: [String: CIImage] = [:]
    /// The preview bracket, lined up once; every method or slider change
    /// re-stacks it instead of registering the frames again.
    private var preparedFocus: PreparedFocusStack?
    /// The stack for the current options, rendered once, so a retouch stroke
    /// only blends over it instead of re-stacking every frame.
    private var stackedBase: (options: FocusStackOptions, image: CGImage)?
    private var renderTask: Task<Void, Never>?
    private let renderer = PhotoStackRenderer()
    private let photoLibrary: PhotoLibraryService
    private let indexPipeline: IndexPipeline

    convenience init(purpose: CombinePurpose, assets: [PHAsset], photoLibrary: PhotoLibraryService, indexPipeline: IndexPipeline) {
        self.init(purpose: purpose, photos: assets.map(PhotoEditOrigin.asset), photoLibrary: photoLibrary,
                  indexPipeline: indexPipeline)
    }

    init(
        purpose: CombinePurpose,
        photos: [PhotoEditOrigin],
        photoLibrary: PhotoLibraryService,
        indexPipeline: IndexPipeline,
        serverWorkDirectory: URL? = nil
    ) {
        self.purpose = purpose
        // Shooting order for every stack: a focus stack registers neighbour
        // to neighbour, and the saved photo takes the first frame's date —
        // in pick order a star trail could land among the last frame's
        // neighbours in the grid. HDR puts its series in exposure order.
        self.photos = purpose == .hdr ? photos : Self.shootingOrder(photos)
        self.serverWorkDirectory = serverWorkDirectory
        self.mode = purpose.defaultMode ?? .average
        self.photoLibrary = photoLibrary
        self.indexPipeline = indexPipeline
        hdr = purpose == .hdr ? try? HDRMergeSession(renderer: renderer) : nil
    }

    var canSave: Bool { preview != nil && !isWorking }

    /// "2 of 40 frames couldn't be lined up and were left out." — nil when every
    /// frame made it in (FS-01.10 §4).
    var excludedFramesMessage: String? {
        guard !excludedFrames.isEmpty else { return nil }
        return String(
            localized: "\(excludedFrames.count) of \(loadedPhotos.count) frames couldn't be lined up and were left out.",
            comment: "Focus Stack panel: frames dropped because alignment failed. First number is dropped frames, second is all frames."
        )
    }

    /// Indices of the sizes whose aspect ratio is within 1% of the shape
    /// most of them share — ties go to the earliest. Not simply the first
    /// frame's: one portrait picked first would leave out every landscape
    /// after it. An empty size matches nothing.
    nonisolated static func matchingShape(_ sizes: [CGSize]) -> [Int] {
        func ratio(_ size: CGSize) -> CGFloat? {
            size.width > 0 && size.height > 0 ? size.width / size.height : nil
        }
        func matches(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) / b <= 0.01 }
        let ratios = sizes.map(ratio)
        var best: (ratio: CGFloat, count: Int)?
        for candidate in ratios.compactMap({ $0 }) {
            let count = ratios.compactMap { $0 }.filter { matches($0, candidate) }.count
            if count > (best?.count ?? 0) { best = (candidate, count) }
        }
        guard let reference = best?.ratio else { return [] }
        return ratios.indices.filter { ratios[$0].map { matches($0, reference) } ?? false }
    }

    /// Loads every frame once at preview resolution. Full resolution is left
    /// until Save: a thirty-frame macro stack at 48 megapixels is gigabytes, and
    /// nobody needs that to choose between Average and Lighten.
    ///
    /// Also what Retry calls: it starts over from every selected photo.
    func loadFrames() async {
        // No `renderTask?.cancel()` here: Retry runs this inside renderTask,
        // and cancelling it would stop the retry before its first frame.
        let work = beginWork()
        blockingStep = .loading
        statusText = String(localized: "Loading \(photos.count) photos…", comment: "Stack screen status while the preview frames load")
        defer { endWork(work) }

        // Built in locals and committed at the end: a load cancelled part-way
        // (Cancel on the card, a Retry over a Retry) leaves the last one's
        // frames and counts exactly as they were.
        var missing: Set<String> = []
        var mismatched: Set<String> = []
        if let hdr {
            // The series' own files, read linear and put in exposure order
            // (FS-01.11 §4); the HDR session keeps the frames. Frames the
            // user left out are not read at all.
            let active = photos.filter { !leftOutFrameIDs.contains($0.id) }
            let loaded = await hdr.load(active) { fraction in
                self.progressFraction = fraction
                self.loadingFrameIndex = self.photoIndex(of: active, at: fraction)
            }
            guard !Task.isCancelled else { return }
            mismatched = Set(hdr.mismatchedPhotoIDs)
            missing = Set(active.map(\.id)).subtracting(loaded.map(\.id)).subtracting(mismatched)
            loadedPhotos = loaded
        } else {
            var frames: [(id: String, image: CIImage)] = []
            for (index, photo) in photos.enumerated() {
                loadingFrameIndex = index
                progressFraction = Double(index) / Double(max(1, photos.count))
                if Task.isCancelled { return }
                guard let image = await Self.previewImage(for: photo, photoLibrary: photoLibrary),
                      let ciImage = CIImage(image: image) else {
                    missing.insert(photo.id)
                    continue
                }
                frames.append((photo.id, ciImage))
            }
            guard !Task.isCancelled else { return }
            let kept = Set(Self.matchingShape(frames.map(\.image.extent.size)))
            mismatched = Set(frames.indices.filter { !kept.contains($0) }.map { frames[$0].id })
            loadedFrames = Dictionary(
                frames.indices.filter(kept.contains).map { (frames[$0].id, frames[$0].image) },
                uniquingKeysWith: { first, _ in first }
            )
            applyFrameSelection()
        }
        missingFrameIDs = missing
        mismatchedFrameIDs = mismatched
        resetStack()
        guard loadedPhotos.count >= CombinePurpose.minimumPhotoCount else {
            preview = nil
            // A missing frame is already on the panel with its Retry; an alert
            // on top would say the same thing twice.
            if missing.isEmpty {
                failure = .load(PhotoStackError.needsTwoImages.localizedDescription)
            }
            return
        }
        // The load is over: an option changed during the render below
        // re-renders instead of being dropped.
        blockingStep = nil
        loadingFrameIndex = nil
        await render()
    }

    /// The photo a load has reached, as an index into `photos`.
    private func photoIndex(of active: [PhotoEditOrigin], at fraction: Double) -> Int? {
        guard !active.isEmpty else { return nil }
        let reached = active[min(active.count - 1, Int(fraction * Double(active.count)))]
        return photos.firstIndex { $0.id == reached.id }
    }

    /// The frames in use — loaded, right shape, not left out — in `photos`
    /// order, which is stacking order.
    private func applyFrameSelection() {
        let used = photos.filter { loadedFrames[$0.id] != nil && !leftOutFrameIDs.contains($0.id) }
        loadedPhotos = used
        previewFrames = used.compactMap { loadedFrames[$0.id] }
    }

    /// Bumped whenever the set of frames changes. Work started on the old
    /// set — an alignment, a merge, a retouch stroke — checks it after
    /// every await and drops its result, so a frame toggled mid-render
    /// cannot bring the old stack back.
    private var frameSetGeneration = 0
    /// The newest load, render or save; only it may clear `isWorking`.
    private var workGeneration = 0

    private func beginWork() -> Int {
        workGeneration += 1
        isWorking = true
        return workGeneration
    }

    /// Ends `work` — unless newer work has started since, which owns the
    /// flags now.
    private func endWork(_ work: Int) {
        guard work == workGeneration else { return }
        isWorking = false
        blockingStep = nil
        loadingFrameIndex = nil
    }

    /// Forgets everything built on the old set of frames.
    private func resetStack() {
        frameSetGeneration += 1
        picksFrameAutomatically = true
        preparedFocus = nil
        stackedBase = nil
        retouchStrokes = []
        retouchFrame = nil
        excludedFrames = []
        cannotLineUp = false
    }

    func retryMissingFrames() {
        renderTask?.cancel()
        renderTask = Task { await loadFrames() }
    }

    // MARK: Frames list (FS-01.09 §3b)

    /// One row per selected photo, in `photos` order.
    var frameRows: [StackFrameRow] {
        let notLinedUp = Set(excludedFrames.compactMap { loadedPhotos.indices.contains($0) ? loadedPhotos[$0].id : nil })
        let used = Set(loadedPhotos.map(\.id))
        let reference = StackFrameExposure.reference(photos.filter { used.contains($0.id) }.compactMap { frameDetails[$0.id] })
        return photos.enumerated().map { index, photo in
            let status: StackFrameRow.Status
            if leftOutFrameIDs.contains(photo.id) {
                status = .leftOut
            } else if let loadingFrameIndex, blockingStep == .loading {
                status = index == loadingFrameIndex ? .loading : index > loadingFrameIndex ? .waiting
                    : missingFrameIDs.contains(photo.id) ? .missing : .used
            } else if missingFrameIDs.contains(photo.id) {
                status = .missing
            } else if mismatchedFrameIDs.contains(photo.id) {
                status = .differentShape
            } else if notLinedUp.contains(photo.id) {
                status = .notLinedUp
            } else if used.contains(photo.id) {
                status = .used
            } else {
                status = .waiting
            }
            let detail = frameDetails[photo.id]
            return StackFrameRow(
                id: photo.id,
                photo: photo,
                name: detail?.name ?? photo.filename,
                exposure: StackFrameExposure.text(detail, reference: purpose == .hdr ? reference : nil),
                status: status
            )
        }
    }

    /// Frames going into the picture: used, and not dropped by alignment.
    var usedFrameCount: Int { loadedPhotos.count - excludedFrames.count }

    /// A row can be taken out or put back once loading is done — and the
    /// last two frames going into the picture stay in. A frame alignment
    /// dropped is not going in, so it can always be taken out.
    func canToggleFrame(_ id: String) -> Bool {
        guard blockingStep == nil else { return false }
        if leftOutFrameIDs.contains(id) { return true }
        guard let index = loadedPhotos.firstIndex(where: { $0.id == id }),
              loadedPhotos.count > CombinePurpose.minimumPhotoCount
        else { return false }
        return excludedFrames.contains(index) || usedFrameCount > CombinePurpose.minimumPhotoCount
    }

    /// Takes a frame out of the picture or puts it back. Retouch strokes were
    /// painted over the old stack, so with strokes it asks first.
    func toggleFrame(_ id: String) {
        guard canToggleFrame(id) else { return }
        if retouchStrokes.isEmpty {
            applyToggle(id)
        } else {
            pendingFrameToggle = id
        }
    }

    func confirmPendingFrameToggle() {
        guard let id = pendingFrameToggle else { return }
        pendingFrameToggle = nil
        applyToggle(id)
    }

    private func applyToggle(_ id: String) {
        if leftOutFrameIDs.contains(id) {
            leftOutFrameIDs.remove(id)
        } else {
            leftOutFrameIDs.insert(id)
        }
        renderTask?.cancel()
        if hdr != nil {
            // The HDR session holds only the frames it merged; the new set is
            // read again (FS-01.09 §3b).
            renderTask = Task { await loadFrames() }
        } else {
            applyFrameSelection()
            resetStack()
            renderTask = Task { await render() }
        }
    }

    func cancel() { renderTask?.cancel() }

    /// Waits for the render or save in flight — for tests.
    func settle() async { await renderTask?.value }

    /// Switches method and puts Radius and Smoothing back to its defaults.
    func selectFocusMethod(_ method: FocusStackOptions.Method) {
        guard method != focusOptions.method else { return }
        requestFocusOptions(.defaults(for: method))
    }

    /// Applies new Method, Radius or Smoothing — unless there are retouch
    /// strokes, which were painted over the stack those options made. Then it
    /// waits for the user to agree to lose them (FS-01.10 §5).
    func requestFocusOptions(_ options: FocusStackOptions) {
        guard options != focusOptions else { return }
        if retouchStrokes.isEmpty {
            focusOptions = options
        } else {
            pendingFocusOptions = options
        }
    }

    func confirmPendingFocusOptions() {
        guard let pendingFocusOptions else { return }
        self.pendingFocusOptions = nil
        retouchStrokes = []
        focusOptions = pendingFocusOptions
    }

    // MARK: Retouch

    /// Painting over the stack from one frame (FS-01.10 §5).
    private(set) var isRetouching = false
    /// In painting order. Only for this session: they are not saved anywhere
    /// but into the photo.
    private(set) var retouchStrokes: [FocusStackRetouchStroke] = []
    /// The frame the brush paints from, as an index into `loadedPhotos`. Nil
    /// until the first stroke picks one.
    private(set) var retouchFrame: Int?
    /// True once the user picked a frame in the strip; until then every
    /// stroke paints from the frame sharpest where it starts.
    private(set) var picksFrameAutomatically = true
    /// Brush width as a fraction of the picture's short edge.
    var brushSize = 0.06
    /// Options waiting on "this clears your retouch" (see `requestFocusOptions`).
    var pendingFocusOptions: FocusStackOptions?

    static let brushSizeRange = 0.01...0.25

    /// The frames a stroke can paint from — the ones that lined up — as
    /// indices into `loadedPhotos`.
    var retouchableFrames: [Int] { preparedFocus?.inputIndices ?? [] }

    var canRetouch: Bool { mode == .focusStack && preparedFocus != nil && preview != nil }

    func beginRetouch() {
        guard canRetouch else { return }
        isRetouching = true
    }

    /// Leaves the brush; the strokes stay in the picture.
    func endRetouch() { isRetouching = false }

    func pickRetouchFrame(_ index: Int?) {
        if let index {
            retouchFrame = index
            picksFrameAutomatically = false
        } else {
            picksFrameAutomatically = true
        }
    }

    /// Adds one stroke, painted through `points` (normalized, top-left
    /// origin), and re-renders.
    func addRetouchStroke(points: [NormalizedPoint]) {
        guard let first = points.first, let prepared = preparedFocus else { return }
        renderTask?.cancel()
        let frameSet = frameSetGeneration
        renderTask = Task {
            let frame: Int
            if !picksFrameAutomatically, let retouchFrame {
                frame = retouchFrame
            } else {
                frame = await renderer.sharpestFrame(in: prepared, at: first, radius: focusOptions.radius)
                // A frame toggled meanwhile: this index is into the old set.
                guard !Task.isCancelled, frameSet == frameSetGeneration else { return }
                retouchFrame = frame
            }
            retouchStrokes.append(FocusStackRetouchStroke(
                frame: frame,
                brush: BrushStroke(points: points, size: brushSize, feather: 0.3, flow: 1, isEraser: false)
            ))
            await render()
        }
    }

    var canUndoRetouch: Bool { !retouchStrokes.isEmpty }

    func undoRetouchStroke() {
        guard !retouchStrokes.isEmpty else { return }
        retouchStrokes.removeLast()
        renderPreview()
    }

    private func renderPreview() {
        // A load in flight renders with the new options when it finishes;
        // cancelling it here would abort a Retry half-way.
        guard blockingStep != .loading else { return }
        renderTask?.cancel()
        renderTask = Task { await render() }
    }

    private func render() async {
        guard loadedPhotos.count >= CombinePurpose.minimumPhotoCount else { return }
        let work = beginWork()
        let frameSet = frameSetGeneration
        statusText = workingText
        defer { endWork(work) }
        // Rendered on the frames still in use, by the render still wanted.
        func isCurrent() -> Bool { !Task.isCancelled && frameSet == frameSetGeneration }
        do {
            let cgImage: CGImage
            var excluded: [Int] = []
            if let hdr {
                cgImage = try await hdr.render(hdrOptions)
                excluded = hdr.prepared?.excludedFrames ?? []
            } else if mode == .focusStack {
                let prepared: PreparedFocusStack
                if let preparedFocus {
                    prepared = preparedFocus
                } else {
                    prepared = try await renderer.prepareFocusStack(images: previewFrames)
                    guard isCurrent() else { return }
                    preparedFocus = prepared
                }
                excluded = prepared.excludedFrames
                let base: CGImage
                if let stackedBase, stackedBase.options == focusOptions {
                    base = stackedBase.image
                } else {
                    base = try await renderer.render(renderer.focusStack(prepared, options: focusOptions))
                    guard isCurrent() else { return }
                    stackedBase = (focusOptions, base)
                }
                if retouchStrokes.isEmpty {
                    cgImage = base
                } else {
                    let retouched = await renderer.retouched(CIImage(cgImage: base), prepared: prepared, strokes: retouchStrokes)
                    cgImage = try await renderer.render(retouched)
                }
            } else {
                cgImage = try await renderer.render(renderer.combine(images: previewFrames, mode: mode))
            }
            guard isCurrent() else { return }
            excludedFrames = excluded
            cannotLineUp = false
            preview = UIImage(cgImage: cgImage)
        } catch PhotoStackError.framesDoNotLineUp {
            guard isCurrent() else { return }
            preview = nil
            cannotLineUp = true
        } catch {
            guard isCurrent(), !(error is CancellationError) else { return }
            failure = .load(error.localizedDescription)
        }
    }

    private var workingText: String {
        if hdr != nil {
            return hdr?.prepared == nil
                ? String(localized: "Lining frames up…", comment: "Stack screen status while frames are aligned")
                : String(localized: "Merging…", comment: "HDR screen status while the series is merged for the preview")
        }
        return mode.needsAlignment
            ? String(localized: "Lining frames up…", comment: "Stack screen status while frames are aligned")
            : String(localized: "Combining…", comment: "Stack screen status while frames are combined")
    }

    /// JPEG quality of a saved combine (FS-01.10 §6).
    static let jpegQuality = 0.95

    /// Re-runs the combine at full resolution and writes a new asset, then
    /// indexes it and tells the grid, so the viewer can open it straight away.
    /// The preview is not saved: it is a 1600pt proxy, and a photographer
    /// stacking macro frames wants every pixel they shot.
    ///
    /// Originals go to a session folder one at a time and are read back lazily
    /// from there, so only one original's bytes are in memory while they load.
    /// The folder is gone when the save ends, cancelled or not.
    func save(format: PhotoOutputFormat = .jpeg) {
        if let hdr {
            saveHDR(hdr, format: format)
            return
        }
        renderTask?.cancel()
        let photos = loadedPhotos
        let written: PhotoOutputFormat = format == .heic && canSaveHEIC ? .heic : .jpeg
        // Set before the task starts, so a row tapped in between sees a save.
        let work = beginWork()
        blockingStep = .saving
        renderTask = Task {
            statusText = String(localized: "Loading full-resolution frames…", comment: "Stack screen status while originals load for saving")
            defer { endWork(work) }
            var session: PhotoStackSession?
            defer { session?.remove() }
            do {
                session = try PhotoStackSession()
                var frames: [CIImage] = []
                var urls: [URL] = []
                var firstFrameProperties: [String: Any] = [:]
                var missing = 0
                for (index, photo) in photos.enumerated() {
                    try Task.checkCancellation()
                    statusText = String(localized: "Loading \(index + 1) of \(photos.count)…", comment: "Stack screen status while originals load, one by one")
                    progressFraction = Double(index) / Double(max(1, photos.count))
                    guard let url = try await Self.originalFile(for: photo, index: index, session: session),
                          let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
                    else { missing += 1; continue }
                    if frames.isEmpty, let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                        firstFrameProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
                    }
                    frames.append(image)
                    urls.append(url)
                }
                // The preview had these frames; a save with fewer would not be
                // the picture the user chose to keep.
                guard missing == 0 else {
                    throw StackSaveError.framesMissing(missing)
                }

                try Task.checkCancellation()
                statusText = workingText
                let cgImage: CGImage
                if mode == .focusStack {
                    // Streamed from the session folder, one frame decoded at a
                    // time, so a long bracket costs no more memory than a short
                    // one (FS-01.10 §6). Same frames, same order as the
                    // preview, so every stroke's frame index names the same
                    // photo at full resolution.
                    frames = []
                    let files = urls
                    acceptsProgress = true
                    defer { acceptsProgress = false }
                    let stacked = try await renderer.streamedFocusStack(
                        frameCount: files.count,
                        frame: { CIImage(contentsOf: files[$0], options: [.applyOrientationProperty: true]) },
                        options: focusOptions,
                        strokes: retouchStrokes,
                        progress: { done, total in
                            Task { @MainActor in
                                // A bar and a percentage, not "frame N of M":
                                // Weighted reads every frame twice.
                                guard self.acceptsProgress else { return }
                                self.statusText = String(
                                    localized: "Stacking at full resolution…",
                                    comment: "Focus Stack status while saving the full-resolution stack; the percentage is on the bar"
                                )
                                self.progressFraction = Double(done) / Double(max(1, total))
                            }
                        }
                    )
                    cgImage = stacked.image
                } else {
                    cgImage = try await renderer.render(renderer.combine(images: frames, mode: mode))
                }

                try Task.checkCancellation()
                statusText = String(localized: "Saving…", comment: "Stack screen status while the new photo is written")
                guard let data = StackedPhotoMetadata.imageData(
                    cgImage,
                    properties: StackedPhotoMetadata.properties(fromFirstFrame: firstFrameProperties),
                    quality: Self.jpegQuality,
                    typeIdentifier: written == .heic ? UTType.heic.identifier : UTType.jpeg.identifier
                ) else {
                    throw PhotoStackError.renderFailed
                }
                try Task.checkCancellation()
                if let serverWorkDirectory {
                    // A server run (FS-17.06 §5b): the file goes to the export
                    // sheet; nothing is written to Photos here.
                    let folder = serverWorkDirectory.appendingPathComponent("Compose-\(UUID().uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let url = folder.appendingPathComponent("stack.\(written.fileExtension)")
                    try data.write(to: url)
                    composedFile = url
                    return
                }
                let name = "ShotDex-\(mode.rawValue)-\(Int(Date().timeIntervalSince1970)).\(written.fileExtension)"
                let assetID = try await photoLibrary.saveImage(data, filename: name)
                _ = await indexPipeline.indexSingle(assetId: assetID)
                photoLibrary.publishAppCreatedAsset()
                savedAssetID = assetID
            } catch is CancellationError {
                // Cancel closed the screen; nothing to report and nothing saved.
            } catch {
                failure = .save(error.localizedDescription)
            }
        }
    }
}

/// Why a save stopped before it wrote anything.
enum StackSaveError: LocalizedError, Equatable {
    case framesMissing(Int)

    var errorDescription: String? {
        switch self {
        case .framesMissing(let count):
            String(
                localized: "\(count) photos couldn't be downloaded. Check the connection and try again.",
                comment: "Stack save failed: some full-resolution originals could not be downloaded (usually iCloud)."
            )
        }
    }
}

extension PhotoStackModel {
    /// Capture time, then original file name (FS-01.10 §4). A server photo's
    /// time is the EXIF date in its file (FS-17.06 §5b).
    static func shootingOrder(_ photos: [PhotoEditOrigin]) -> [PhotoEditOrigin] {
        let frames = photos.map { photo in
            FocusStackOrder.Frame(id: photo.id, captureDate: photo.captureDate, fileName: photo.filename)
        }
        let byID = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return FocusStackOrder.sorted(frames).compactMap { byID[$0] }
    }

    /// The name the export sheet starts from: the first frame's, with the
    /// tool's suffix.
    var composedTool: ServerComposedName.Tool {
        switch purpose {
        case .focusStack: .focusStack
        case .hdr: .hdr
        case .panorama, .stackExposures: .stack
        }
    }

    /// The panel's HDR warnings — frames left out, not a bracket, not all
    /// RAW, highlights clipped in every frame (FS-01.11 §4, §5).
    var hdrNotes: [String] { hdr?.notes ?? [] }

    /// False where this device cannot write HEIC: Save says so and writes
    /// JPEG (FS-01.11 §6, as the editor's Save).
    var canSaveHEIC: Bool { PhotoEditingService.supportsHEICEncoding }

    /// Saves the HDR merge at full resolution as `format`, JPEG where HEIC
    /// cannot be written.
    private func saveHDR(_ hdr: HDRMergeSession, format: PhotoOutputFormat) {
        renderTask?.cancel()
        let written: PhotoOutputFormat = format == .heic && canSaveHEIC ? .heic : .jpeg
        let options = hdrOptions
        let work = beginWork()
        blockingStep = .saving
        renderTask = Task {
            statusText = String(localized: "Merging at full resolution…", comment: "HDR screen status while the full-resolution merge is saved")
            defer { endWork(work) }
            let type: UTType = written == .heic ? .heic : .jpeg
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("HDR-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent("hdr.\(written.fileExtension)")
                acceptsProgress = true
                defer { acceptsProgress = false }
                try await hdr.save(options: options, type: type, to: url) { fraction in
                    Task { @MainActor in
                        guard self.acceptsProgress else { return }
                        self.statusText = String(
                            localized: "Merging at full resolution…",
                            comment: "HDR screen status while the full-resolution merge is saved"
                        )
                        self.progressFraction = fraction
                    }
                }
                acceptsProgress = false
                try Task.checkCancellation()
                statusText = String(localized: "Saving…", comment: "Stack screen status while the new photo is written")
                if let serverWorkDirectory {
                    let out = serverWorkDirectory.appendingPathComponent("Compose-\(UUID().uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                    let target = out.appendingPathComponent(url.lastPathComponent)
                    try FileManager.default.moveItem(at: url, to: target)
                    composedFile = target
                    return
                }
                let data = try Data(contentsOf: url)
                let name = "ShotDex-HDR-\(Int(Date().timeIntervalSince1970)).\(written.fileExtension)"
                let assetID = try await photoLibrary.saveImage(data, filename: name)
                _ = await indexPipeline.indexSingle(assetId: assetID)
                photoLibrary.publishAppCreatedAsset()
                savedAssetID = assetID
            } catch is CancellationError {
                // Cancel closed the screen; nothing saved.
            } catch StripImageWriter.Failure.cancelled {
                // The same, caught inside the merge.
            } catch {
                failure = .save(error.localizedDescription)
            }
        }
    }

    /// The original on disk for the full-resolution pass: a server copy as it
    /// is, a library original written into the session folder.
    static func originalFile(for photo: PhotoEditOrigin, index: Int, session: PhotoStackSession?) async throws -> URL? {
        switch photo {
        case .serverFile, .fileCopy:
            return photo.localFileURL
        case .asset(let asset):
            guard let data = await originalData(for: asset) else { return nil }
            return try session?.store(data, index: index)
        }
    }

    /// One frame at proxy resolution, through the viewer's own request path so
    /// an iCloud-only original is fetched rather than skipped.
    static func previewImage(for photo: PhotoEditOrigin, photoLibrary: PhotoLibraryService) async -> UIImage? {
        switch photo {
        case .serverFile, .fileCopy:
            guard let url = photo.localFileURL else { return nil }
            return await PhotoOriginFile.loadImage(at: url, maxPixelSize: 1600)
        case .asset(let asset):
            return await previewImage(for: asset, photoLibrary: photoLibrary)
        }
    }

    static func previewImage(for asset: PHAsset, photoLibrary: PhotoLibraryService) async -> UIImage? {
        await withCheckedContinuation { continuation in
            var hasResumed = false
            _ = photoLibrary.requestDetailImage(
                for: asset,
                targetSize: CGSize(width: 1600, height: 1600),
                allowNetwork: true,
                progress: { _ in }
            ) { image, isDegraded in
                // The request calls back more than once as better data lands;
                // take the first final one and ignore the rest.
                guard !isDegraded, !hasResumed else { return }
                hasResumed = true
                continuation.resume(returning: image)
            }
        }
    }

    /// The original file's bytes, for the full-resolution pass at save time.
    static func originalData(for asset: PHAsset) async -> Data? {
        await PhotoLibraryService.originalImageData(for: asset)
    }
}
