import AVFoundation
import Photos
import SwiftUI

/// The external screen (FS-26 §4, board `IP_ExternalScreen`): black, no
/// chrome, the projected photo fitted to the display's real frame. Never
/// takes touches — the scene is non-interactive.
///
/// Row 28e draws the Viewer's photo: the zoom region (Match iPad Zoom), the
/// 0.3 s crossfade between photos (cut under Reduce Motion), HDR on a display
/// that reports extended range, and the Show Info line. Row 28f plays the
/// Viewer's video on the Viewer's own player (a second layer), over the
/// clip's still until its first frame is up. Row 28g draws the editor's frame
/// (`ExternalDisplayModel.editFrame`, the photo itself until the first one is
/// up) and Compare's A/B pair (`ExternalComparePair`). Row 28h draws the
/// slideshow's photo as a Viewer photo (whole, crossfaded, Show Info) and
/// decodes its next one ahead. Row 28i draws the Video Studio's project
/// (`ExternalStudioFrame`) on the studio's own player.
struct ExternalScreenView: View {
    /// The scene session this screen is drawn on: its own display's pixels.
    let session: String
    /// For the Show Info line (the index row and caption).
    let database: AppDatabase

    @Environment(ExternalDisplayModel.self) private var model
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Show Info (off) and Match iPad Zoom (on): one key each for every
    /// device, set from the External Display menu (FS-26 §5, §7).
    @AppStorage(SettingsKeys.externalDisplayShowsInfo) private var showsInfo = false
    @AppStorage(SettingsKeys.externalDisplayMatchesZoom) private var matchesZoom = true
    /// One loader for the screen's life: the photo on screen stays up
    /// until the next one is ready, so browsing never flashes black.
    @State private var loader = ExternalPhotoLoader()
    /// The region the photo now drawn was shown at, with its photo — kept
    /// while the next photo loads, so the held photo does not jump back to
    /// Fit, and never applied to another photo.
    @State private var heldRegion: (assetId: String, region: CGRect?)?
    @State private var info: Info?

    /// The Show Info text of one photo.
    struct Info: Equatable {
        let assetId: String
        let line: String?
        let caption: String?
    }

    var body: some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            ZStack(alignment: .topLeading) {
                Color.black
                if let projectId = studioProjectId, let studio = model.studio(for: projectId) {
                    // The Video Studio's project: its frame from the studio's
                    // own player, overlays re-drawn at this size (row 28i).
                    ExternalStudioFrame(studio: studio, player: model.studioPlayer(for: projectId))
                        .zIndex(1)
                } else if let pair = comparePair {
                    // Compare A/B: a pair of its own, each half decoded at
                    // half the screen (FS-26 §4 Compare row, AC-7).
                    ExternalComparePair(a: pair.a, b: pair.b, pixels: pixels(for: proxy.size))
                        .zIndex(1)
                } else if let edit = editImage, let shownId = assetId {
                    // The editor's frame replaces the photo in place: a
                    // slider moves the picture, it does not dissolve it.
                    fitted(edit, in: bounds)
                        .id(shownId)
                        .zIndex(1)
                } else if let image = loader.image, let shownId = loader.imageAssetId, assetId != nil {
                    photo(image, assetId: shownId, in: bounds)
                        // One layer per photo: a new photo fades in over the
                        // old one, which stays fully up until the fade ends
                        // (no dark dip on a TV); a sharper decode of the same
                        // photo replaces it in place.
                        .id(shownId)
                        .zIndex(1)
                        .transition(.asymmetric(
                            insertion: .opacity,
                            removal: .opacity.animation(.linear(duration: 0.01)
                                .delay(AppTheme.Motion.externalCrossfadeDuration))
                        ))
                }
                // A video: the Viewer's player on a layer of this scene,
                // fitted like the still under it (FS-26 §4 Viewer video row).
                if let assetId, let player = model.player(for: assetId) {
                    ExternalVideoLayer(player: player)
                        .id(ObjectIdentifier(player))
                        .zIndex(1.5)
                }
                if showsInfo, let info, info.assetId == loader.imageAssetId, assetId != nil {
                    infoBand(info)
                        .zIndex(2)
                        .transition(.opacity)
                }
                // Black (Blank, Hidden, a withdrawn photo) covers everything
                // at the next frame, whatever is still leaving underneath.
                if isBlack {
                    Color.black.zIndex(3)
                }
            }
            // Photo to photo: the crossfade; Reduce Motion cuts (a dissolve
            // would be allowed, a cut is the plainest). Going to black —
            // Blank, Hidden, a withdrawn photo — always cuts: privacy does
            // not fade (AC-5: black at the next frame).
            .animation(reduceMotion || isBlack
                       ? nil : .easeInOut(duration: AppTheme.Motion.externalCrossfadeDuration),
                       value: loader.imageAssetId)
            .onChange(of: request(in: proxy.size), initial: true) { _, request in
                configureFiles()
                if let request {
                    loader.load(assetId: request.assetId, pixelSize: request.pixelSize, turns: request.turns)
                } else {
                    // Black (Blank, Hidden, nothing yet): the decoded image
                    // goes too, it is never kept behind the black.
                    loader.clear()
                }
            }
            // A saved edit held over its photo goes once the photo itself is
            // decoded sharp again (with the edit in it), or cannot be.
            .onChange(of: heldEditSettled) { _, settled in
                if settled, let assetId { model.releaseHeldEdit(assetId: assetId) }
            }
            .onChange(of: regionKey, initial: true) { _, key in
                if key.isCurrent, let id = assetId { heldRegion = (id, key.region) }
            }
            // Sharpen on release (FS-26 §9): once the region has held still
            // for 300 ms, the region alone is decoded at the display's size;
            // back at Fit the crop goes.
            .task(id: sharpenKey(in: proxy.size)) {
                guard let key = sharpenKey(in: proxy.size), let region = key.region else {
                    loader.endSharpen()
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                loader.sharpen(region: region, displayPixels: key.pixels)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onDisappear { loader.clear() }
        // On connect and after every library change (≤ 1/s): a photo on
        // screen that was deleted or hidden anywhere — the Photos app, another
        // device, a ShotDex path with no hook — leaves the screen (FS-26 §4);
        // a download that failed is tried again.
        .task(id: photoLibrary.libraryChangeToken) {
            configureFiles()
            withdrawGonePhotos()
            loader.retry()
        }
        .task(id: showsInfo ? assetId : nil) { await loadInfo() }
        // Slideshow (FS-26 §7, AC-17): the next photo is decoded ahead once
        // the photo up is final and its crossfade is over — never a third
        // display-sized image alive.
        .task(id: prefetchKey) { await prefetchNextSlide() }
    }

    // MARK: Slideshow decode-ahead

    private struct PrefetchKey: Equatable {
        var current: String?
        var next: String?
        var shown: String?
        var shownIsFinal: Bool
        var pixels: CGSize
    }

    private var prefetchKey: PrefetchKey {
        let current: String? = if case .item(.slideshow(let id)) = model.content { id } else { nil }
        return PrefetchKey(current: current, next: current.flatMap { model.slideshowNext(after: $0) },
                           shown: loader.imageAssetId, shownIsFinal: loader.isFinal,
                           pixels: model.display(for: session)?.pixelSize ?? .zero)
    }

    private func prefetchNextSlide() async {
        let key = prefetchKey
        // Right after a change the outgoing photo may still be fading out:
        // anything that must go goes now, the decode waits for the fade.
        apply(ExternalSlideshowPrefetch.decision(current: key.current, next: key.next, shown: key.shown,
                                                 shownIsFinal: key.shownIsFinal, isFading: true,
                                                 held: loader.aheadAssetId), pixels: key.pixels)
        guard key.current != nil, key.next != nil else { return }
        // The outgoing layer leaves 0.3 s + 0.01 s after the change; a margin
        // for a busy main thread.
        try? await Task.sleep(for: .seconds(AppTheme.Motion.externalCrossfadeDuration + 0.15))
        guard !Task.isCancelled else { return }
        apply(ExternalSlideshowPrefetch.decision(current: key.current, next: key.next, shown: key.shown,
                                                 shownIsFinal: key.shownIsFinal, isFading: false,
                                                 held: loader.aheadAssetId), pixels: key.pixels)
    }

    private func apply(_ decision: ExternalSlideshowPrefetch.Decision, pixels: CGSize) {
        switch decision {
        case .keep: break
        case .drop: loader.dropAhead()
        case .fetch(let id):
            guard pixels.width > 0 else { return }
            loader.prefetch(assetId: id, pixelSize: pixels, turns: photoLibrary.turns.turns(of: id))
        }
    }

    // MARK: Drawing

    /// The photo fitted (or its zoom region fitted, extra black), HDR when
    /// the display can show it.
    private func photo(_ image: UIImage, assetId: String, in bounds: CGRect) -> some View {
        let region = ExternalZoomMapping.drawnRegion(region(of: assetId), matchesZoom: matchesZoom)
        let placement = ExternalZoomMapping.placement(photoSize: image.size, region: region, in: bounds)
        let crop = loader.crop.flatMap { $0.assetId == assetId && $0.region == region ? $0.image : nil }
        return ZStack(alignment: .topLeading) {
            if let crop {
                Image(uiImage: crop)
                    .resizable()
                    .interpolation(.high)
                    .allowedDynamicRange(dynamicRange)
                    .frame(width: placement.clip.width, height: placement.clip.height)
                    .offset(x: placement.clip.minX, y: placement.clip.minY)
            } else {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .allowedDynamicRange(dynamicRange)
                    .frame(width: placement.imageFrame.width, height: placement.imageFrame.height)
                    .offset(x: placement.imageFrame.minX, y: placement.imageFrame.minY)
            }
        }
        .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        // Only the visible part: outside it the screen is black.
        .mask(alignment: .topLeading) {
            Rectangle()
                .frame(width: placement.clip.width, height: placement.clip.height)
                .offset(x: placement.clip.minX, y: placement.clip.minY)
        }
    }

    /// HDR on a display that reports extended range (FS-26 §4); standard
    /// range elsewhere, as the Viewer draws it.
    private var dynamicRange: Image.DynamicRange {
        model.display(for: session)?.supportsHighDynamicRange == true ? .high : .standard
    }

    /// Board `IP_ExternalScreen` content `info`: a 96pt band of black 30 %
    /// at the bottom, the line 17pt medium white 88 % 48pt from the left
    /// and 24pt from the bottom, the caption under it 15pt white 70 %.
    private func infoBand(_ info: Info) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0), location: 0),
                    .init(color: .black.opacity(0.3), location: 0.4),
                    .init(color: .black.opacity(0.3), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    if let line = info.line {
                        Text(verbatim: line)
                            .font(.system(size: 17, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.88))
                    }
                    if let caption = info.caption {
                        Text(verbatim: caption)
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                .padding(.leading, Self.infoInset)
                .padding(.trailing, Self.infoInset)
                .padding(.bottom, 24)
            }
            .frame(height: Self.infoBandHeight)
        }
    }

    private static let infoBandHeight: CGFloat = 96
    private static let infoInset: CGFloat = 48

    // MARK: State

    /// Nothing is shown: Blank, Hidden, a withdrawn photo, nothing yet.
    private var isBlack: Bool { model.content == .black }

    /// The Video Studio project on screen, if that is what it shows.
    private var studioProjectId: String? {
        guard case .item(.videoStudio(let id)) = model.content else { return nil }
        return id
    }

    /// Compare's pair, when that is what the screen shows.
    private var comparePair: (a: String, b: String)? {
        guard case .item(.compare(let a, let b)) = model.content else { return nil }
        return (a, b)
    }

    /// The editor's frame of the photo on screen, or a saved edit held while
    /// the photo is decoded again after the editor closed.
    private var editImage: UIImage? {
        guard let assetId else { return nil }
        if let frame = model.editFrame(for: assetId) { return frame.image }
        guard !heldEditSettled else { return nil }
        return model.heldEdit(for: assetId)?.image
    }

    /// The photo under a held edit is up sharp again, or failed for good.
    private var heldEditSettled: Bool {
        guard let assetId, model.heldEdit(for: assetId) != nil else { return false }
        return (loader.imageAssetId == assetId && loader.isFinal) || loader.hasFailed
    }

    /// The editor's frame, fitted on black, no zoom region (the editor's
    /// zoom is a working view, not the picture).
    private func fitted(_ image: UIImage, in bounds: CGRect) -> some View {
        let frame = ExternalProjectionGeometry.fit(image.size, in: bounds)
        return Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .allowedDynamicRange(dynamicRange)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
    }

    /// The photo the screen shows now, or `nil` for black.
    private var assetId: String? {
        guard case .item(let item) = model.content else { return nil }
        switch item {
        case .photo(let id, _), .video(let id), .edit(let id), .slideshow(let id):
            return id
        case .compare, .videoStudio:
            return nil
        }
    }

    /// The Viewer's zoom region (Match iPad Zoom), as reported.
    private var reportedRegion: CGRect? {
        guard case .item(.photo(_, let region)) = model.content else { return nil }
        return region
    }

    private struct RegionKey: Equatable {
        var region: CGRect?
        /// The photo drawn is the one the region belongs to.
        var isCurrent: Bool
    }

    /// The region to draw `assetId` at: the Viewer's live one when it is the
    /// photo the iPad shows, else the one it was last shown at.
    private func region(of id: String) -> CGRect? {
        if id == assetId { return reportedRegion }
        return heldRegion?.assetId == id ? heldRegion?.region : nil
    }

    /// The file of a photo with no PhotoKit asset, before the first load
    /// (the loader has no environment of its own).
    private func configureFiles() {
        let kept = photoLibrary.keptFileURL
        let file = photoLibrary.filePhotoURL
        loader.fileURL = { id in kept(id) ?? file(id) }
    }

    private var regionKey: RegionKey {
        RegionKey(region: reportedRegion, isCurrent: assetId != nil && loader.imageAssetId == assetId)
    }

    private struct SharpenKey: Equatable {
        var region: CGRect?
        var pixels: CGSize
        var isFinal: Bool
        var assetId: String?
    }

    private func sharpenKey(in size: CGSize) -> SharpenKey? {
        guard matchesZoom, regionKey.isCurrent, let region = reportedRegion else { return nil }
        return SharpenKey(region: region, pixels: pixels(for: size), isFinal: loader.isFinal,
                          assetId: loader.imageAssetId)
    }

    private func pixels(for size: CGSize) -> CGSize {
        model.display(for: session)?.pixelSize
            ?? CGSize(width: size.width * displayScale, height: size.height * displayScale)
    }

    private func request(in size: CGSize) -> ExternalPhotoLoader.Request? {
        // The editor's frame replaces the photo: no second display-sized
        // decode held under it (FS-26 §7, two at most).
        guard let assetId, model.editFrame(for: assetId) == nil else { return nil }
        return .init(assetId: assetId, pixelSize: pixels(for: size), turns: photoLibrary.turns.turns(of: assetId))
    }

    private func withdrawGonePhotos() {
        guard case .item(let item) = model.content else { return }
        let ids = item.assetIds
        guard !ids.isEmpty else { return }
        let assets = PhotoLibraryService.fetchAssets(ids: Array(ids))
        let found = Set(assets.map(\.localIdentifier))
        let hidden = Set(assets.filter(\.isHidden).map(\.localIdentifier))
        // A file photo has no asset: gone only if its file is gone too.
        let gone = ids.filter { id in
            hidden.contains(id) || (!found.contains(id) && loader.fileURL(id) == nil)
        }
        if !gone.isEmpty { model.withdraw(gone) }
    }

    /// The Show Info line of the photo on screen, from the index (camera,
    /// lens, exposure, file name) and its caption.
    private func loadInfo() async {
        guard showsInfo, let assetId else { info = nil; return }
        let read = try? await PhotoInfoQueries(database: database).info(photoId: assetId)
        guard !Task.isCancelled else { return }
        let metadata = read?.metadata
        let line = ExternalInfoLine.text(
            camera: metadata.flatMap { $0.normalizedCameraModel ?? $0.cameraModel },
            lens: metadata.flatMap { $0.normalizedLensModel ?? $0.lensModel },
            shutter: metadata?.shutterSpeedDisplay,
            aperture: metadata?.aperture,
            iso: metadata?.iso,
            filename: metadata?.originalFilename ?? read?.fileName
        )
        let caption = read?.caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        info = Info(assetId: assetId, line: line, caption: caption?.isEmpty == false ? caption : nil)
    }
}

/// The external scene's own `AVPlayerLayer` on the Viewer's player (FS-26
/// §4): one decode, two layers. Fitted on clear, so the clip's still shows
/// under it until the first frame is ready; never takes touches.
private struct ExternalVideoLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        // The player outlives this layer (the Viewer owns it).
        view.playerLayer.player = nil
    }

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// Compare A/B on the external screen (FS-26 §4 Compare row, AC-7; board
/// `IP_ExternalScreen` content `compare`): A left, B right, each fitted to
/// its half, `A` / `B` 15pt semibold white 60 % 16pt under each photo. No
/// Keep/Delete marks, no chips, no filmstrip. Each half decodes at half the
/// screen's pixels, so the pair costs one screen of memory.
private struct ExternalComparePair: View {
    let a: String
    let b: String
    /// The screen's pixels.
    let pixels: CGSize

    @Environment(PhotoLibraryService.self) private var photoLibrary
    /// Made on first use: a `@State` initial value is built on every parent
    /// pass and thrown away.
    @State private var loaders: [ExternalPhotoLoader] = []

    var body: some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(0..<2, id: \.self) { side in
                    // The photo up stays until the pane's next one is decoded:
                    // stepping a pane never leaves a hole on the client's screen.
                    let shown = loaders.indices.contains(side) ? loaders[side].image : nil
                    let pane = ExternalCompareLayout.pane(side, photoSize: shown?.size, in: bounds)
                    let scale = ExternalCompareLayout.scale(for: bounds)
                    if let shown {
                        Image(uiImage: shown)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: pane.photo.width, height: pane.photo.height)
                            .offset(x: pane.photo.minX, y: pane.photo.minY)
                    }
                    Text(verbatim: side == 0 ? "A" : "B")
                        .font(.system(size: ExternalCompareLayout.labelSize * scale, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize()
                        .frame(width: 40 * scale)
                        .offset(x: pane.labelTop.x - 20 * scale, y: pane.labelTop.y)
                }
            }
            .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        }
        .onChange(of: requestKey, initial: true) { _, _ in
            if loaders.isEmpty { loaders = [ExternalPhotoLoader(), ExternalPhotoLoader()] }
            let half = CGSize(width: pixels.width / 2, height: pixels.height)
            // A folder, drive or kept photo reads from its file, as the
            // single photo does.
            let kept = photoLibrary.keptFileURL
            let file = photoLibrary.filePhotoURL
            for side in 0..<2 {
                loaders[side].fileURL = { id in kept(id) ?? file(id) }
                loaders[side].load(assetId: ids[side], pixelSize: half, turns: photoLibrary.turns.turns(of: ids[side]))
            }
        }
        .onDisappear { loaders.forEach { $0.clear() } }
    }

    private var ids: [String] { [a, b] }

    private struct RequestKey: Equatable {
        var ids: [String]
        var pixels: CGSize
        var turns: [Int]
    }

    private var requestKey: RequestKey {
        RequestKey(ids: ids, pixels: pixels, turns: ids.map { photoLibrary.turns.turns(of: $0) })
    }
}
