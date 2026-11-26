import Photos
import SwiftUI

/// The external screen (FS-26 §4, board `IP_ExternalScreen`): black, no
/// chrome, the projected photo fitted to the display's real frame inside
/// the TV's safe area. Never takes touches — the scene is non-interactive.
///
/// Row 28d draws `black` and the Viewer's photo (whole photo). The zoom
/// region (28e), video (28f), edit and A/B pair (28g), slideshow (28h) and
/// Video Studio frame (28i) are drawn by those rows; until then they fall
/// back to the plain photo where there is one, black where there is not.
struct ExternalScreenView: View {
    /// The scene session this screen is drawn on: its own display's pixels.
    let session: String

    @Environment(ExternalDisplayModel.self) private var model
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.displayScale) private var displayScale
    /// One loader for the screen's life: the photo on screen stays up
    /// until the next one is ready, so browsing never flashes black on the
    /// client's TV.
    @State private var loader = ExternalPhotoLoader()

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if assetId != nil, let image = loader.image {
                    let rect = ExternalProjectionGeometry.fit(image.size,
                                                              in: CGRect(origin: .zero, size: proxy.size))
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
            .onChange(of: request(in: proxy.size), initial: true) { _, request in
                if let request {
                    loader.load(assetId: request.assetId, pixelSize: request.pixelSize)
                } else {
                    // Black (Blank, Hidden, nothing yet): the decoded image
                    // goes too, it is never kept behind the black.
                    loader.clear()
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onDisappear { loader.clear() }
        // On connect and after every library change (≤ 1/s): a photo on
        // screen that was deleted or hidden anywhere — the Photos app, another
        // device, a ShotDex path with no hook — leaves the screen (FS-26 §4).
        .task(id: photoLibrary.libraryChangeToken) { withdrawGonePhotos() }
    }

    private func withdrawGonePhotos() {
        guard case .item(let item) = model.content else { return }
        let ids = item.assetIds
        guard !ids.isEmpty else { return }
        let visible = Set(PhotoLibraryService.fetchAssets(ids: Array(ids))
            .filter { !$0.isHidden }.map(\.localIdentifier))
        let gone = ids.subtracting(visible)
        if !gone.isEmpty { model.withdraw(gone) }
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

    private func request(in size: CGSize) -> ExternalPhotoLoader.Request? {
        guard let assetId else { return nil }
        let pixels = model.display(for: session)?.pixelSize
            ?? CGSize(width: size.width * displayScale, height: size.height * displayScale)
        return .init(assetId: assetId, pixelSize: pixels)
    }
}

/// Decodes the projected photo at the display's pixel size (never above the
/// photo's own), with its own PhotoKit request outside the Viewer's detail
/// cache: a 4K decode is ~28 MB and must not push the Viewer's neighbouring
/// pages out. The previous photo stays up until the new one is ready. A
/// degraded rendition is drawn only if the final is slow (an iCloud
/// download), so a local photo never pops from soft to sharp; it is never
/// kept as final (FS-26 §7). Row 28e moves this onto the Viewer's full
/// ladder (iCloud progress, 0.3 s crossfade, HDR, a failed-download state).
@MainActor
@Observable
final class ExternalPhotoLoader {
    struct Request: Equatable {
        let assetId: String
        let pixelSize: CGSize
    }

    /// How long a final may take before the degraded rendition is shown.
    static let degradedGrace: Duration = .milliseconds(250)

    private(set) var image: UIImage?
    @ObservationIgnored private var current: Request?
    @ObservationIgnored private var hasFinal = false
    /// `image` is the current request's photo (degraded or final), not
    /// the previous one held over.
    @ObservationIgnored private var showsCurrent = false
    @ObservationIgnored private var requestId = PHInvalidImageRequestID
    /// Bumped by every load and clear: a callback already queued behind the
    /// main-actor hop for an older request is dropped.
    @ObservationIgnored private var generation = 0

    /// Starts decoding the photo unless it is already the one loading or
    /// shown. The image on screen stays until the new one arrives.
    func load(assetId: String, pixelSize: CGSize) {
        let request = Request(assetId: assetId, pixelSize: pixelSize)
        guard request != current else { return }
        cancelRequest()
        current = request
        hasFinal = false
        showsCurrent = false
        guard let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first,
              // Belt and braces for FS-26 §4: a photo hidden since it was
              // shown is not drawn.
              !asset.isHidden else {
            image = nil
            return
        }
        let target = ExternalProjectionGeometry.decodeSize(
            for: CGSize(width: asset.pixelWidth, height: asset.pixelHeight),
            displayPixels: pixelSize
        )
        guard target.width > 0 else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        requestId = PHImageManager.default().requestImage(
            for: asset, targetSize: target, contentMode: .aspectFit, options: options,
            resultHandler: Self.handler(for: self, generation: generation)
        )
    }

    /// Black: the request stops and the decoded image is released.
    func clear() {
        cancelRequest()
        current = nil
        hasFinal = false
        showsCurrent = false
        image = nil
    }

    private func cancelRequest() {
        generation += 1
        guard requestId != PHInvalidImageRequestID else { return }
        PHImageManager.default().cancelImageRequest(requestId)
        requestId = PHInvalidImageRequestID
    }

    /// PhotoKit calls back on a queue of its own, so the handler is built
    /// outside the main actor and hops onto it.
    private nonisolated static func handler(
        for loader: ExternalPhotoLoader, generation: Int
    ) -> @Sendable (UIImage?, [AnyHashable: Any]?) -> Void {
        return { [weak loader] image, info in
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            // PhotoKit hands the image over once and keeps no reference.
            let delivery = Delivery(image: image)
            Task { @MainActor in
                loader?.receive(delivery.image, isDegraded: isDegraded, generation: generation)
            }
        }
    }

    private struct Delivery: @unchecked Sendable {
        let image: UIImage?
    }

    private func receive(_ image: UIImage?, isDegraded: Bool, generation: Int) {
        guard generation == self.generation else { return }
        guard isDegraded else {
            // The request is over. A failed final (iCloud offline) keeps this
            // photo's degraded rendition if one is up, else goes black —
            // never the previous photo while the iPad shows this one.
            requestId = PHInvalidImageRequestID
            if let image {
                self.image = image
                hasFinal = true
                showsCurrent = true
            } else if !showsCurrent {
                self.image = nil
            }
            return
        }
        guard let image, !hasFinal else { return }
        let delivery = Delivery(image: image)
        Task {
            try? await Task.sleep(for: Self.degradedGrace)
            guard generation == self.generation, !hasFinal else { return }
            self.image = delivery.image
            showsCurrent = true
        }
    }
}
