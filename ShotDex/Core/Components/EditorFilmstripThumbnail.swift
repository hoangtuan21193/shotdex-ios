import Photos
import SwiftUI

// iOS only: `UIImage` and the tier-D type ramp.
#if os(iOS)

/// Where a filmstrip photo's original is, as far as this run knows.
enum FilmstripOriginalState: Equatable {
    case inCloud
    /// The preloader is bringing it down: 0…1.
    case downloading(Double)
    case local
}

/// One filmstrip thumbnail. Its own view so the request is cancelled when the
/// cell scrolls away, rather than every photo in a long selection being fetched
/// the moment the editor opens.
struct EditorFilmstripThumbnail: View {
    @Environment(\.theme) private var theme
    let photo: PhotoEditOrigin
    let photoLibrary: PhotoLibraryService
    /// Where the original is (FS-02.06 AC-13): a glyph while it is only in
    /// iCloud, a ring with no number while the preloader brings it down.
    var original: FilmstripOriginalState?

    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID?
    @State private var isFetchingFromCloud = false

    var body: some View {
        Rectangle()
            .fill(theme.tools.control)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if isFetchingFromCloud {
                    ProgressView()
                        .tint(theme.tools.secondaryText)
                } else {
                    Image(systemName: "photo")
                        .font(EditorTheme.font(.headline))
                        .foregroundStyle(theme.tools.dimText)
                }
            }
            .clipped()
            .overlay(alignment: .topTrailing) { originalBadge }
            .onAppear(perform: load)
            .onDisappear(perform: cancel)
    }

    @ViewBuilder private var originalBadge: some View {
        switch original {
        case .inCloud?:
            IconDisc("icloud", side: 16, font: EditorTheme.font(.micro, weight: .semibold),
                     glyph: Color.white, fill: Color.black.opacity(0.55))
                .padding(2)
                .accessibilityLabel(String(localized: "Original in iCloud"))
        case .downloading(let fraction)?:
            ICloudDownloadRing(progress: fraction)
                .scaleEffect(0.73)
                .frame(width: 16, height: 16)
                .background(Circle().fill(.black.opacity(0.55)))
                .padding(2)
        default:
            EmptyView()
        }
    }

    /// Local first, then iCloud. With Optimize Storage on — which is the normal
    /// state of a full library — a local-only request returns nothing for most
    /// frames, and the strip was a row of blank grey tiles with no way to tell
    /// whether they were loading or broken.
    private func load() {
        cancel()
        let side = EditorLayoutMetrics.filmstripThumbnailSide * 3
        if let url = photo.localFileURL {
            // Already on disk: ImageIO's thumbnail, off the main thread.
            Task {
                let thumbnail = await Task.detached {
                    EmbeddedPreview.thumbnail(ofFileAt: url, maxPixelSize: Int(side))?.image
                }.value
                if let thumbnail { image = UIImage(cgImage: thumbnail) }
            }
            return
        }
        guard let asset = photo.asset else { return }
        let size = CGSize(width: side, height: side)
        requestID = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: size,
            allowNetwork: false
        ) { result in
            if let result {
                image = result
                return
            }
            isFetchingFromCloud = true
            requestID = photoLibrary.requestThumbnail(
                for: asset,
                targetSize: size,
                allowNetwork: true
            ) { downloaded in
                isFetchingFromCloud = false
                if let downloaded { image = downloaded }
            }
        }
    }

    private func cancel() {
        if let requestID { photoLibrary.cancelThumbnailRequest(requestID) }
        requestID = nil
    }
}

#endif
