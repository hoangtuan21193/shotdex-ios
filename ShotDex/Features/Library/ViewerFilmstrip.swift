#if os(iOS)
import Photos
import SwiftUI

/// The viewer's filmstrip in the iPad frame (FS-21.02 §3, board `IP_Viewer`,
/// row 22f3): 100pt at the foot of the photo's column, 64pt thumbnails 6
/// apart, the photo on screen ringed in amber; a tap jumps to that photo.
/// It goes with the rest of the chrome on a tap (FS-02 §8, AC-62). Cells are
/// lazy and keyed by position, so a 55,000-photo grid costs only what is on
/// screen.
struct ViewerFilmstrip: View {
    @Environment(\.theme) private var theme
    let source: any PhotoBrowsingSource
    let currentIndex: Int
    /// Room the inspector column takes on the trailing side: the strip ends
    /// at its edge, so the current photo is never centred under it (R1,
    /// measured: the scroll view ran its cells 360pt under the column).
    var trailingInset: CGFloat = 0
    /// The page's own background: the window's colour, black under a clip.
    /// Nil: the theme's page.
    var background: Color? = nil
    let select: (Int) -> Void

    static let height: CGFloat = 100
    static let cellSide: CGFloat = 64
    static let spacing: CGFloat = 6

    /// Assets by id, so a cell scrolled back into view does not ask
    /// PhotoKit again (a fetch per cell on the main actor, R1).
    @State private var assets = ViewerFilmstripAssets()

    private var pageColor: Color { background ?? theme.page }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Self.spacing) {
                    ForEach(0..<source.photoCount, id: \.self) { index in
                        ViewerFilmstripCell(
                            source: source,
                            assets: assets,
                            index: index,
                            count: source.photoCount,
                            isCurrent: index == currentIndex,
                            ringGap: pageColor,
                            select: select
                        )
                        .id(index)
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.lg)
                // Board: the cells sit near the top, the home indicator under them.
                .padding(.top, AppTheme.Spacing.md)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(.trailing, trailingInset)
            .onAppear { proxy.scrollTo(currentIndex, anchor: .center) }
            .onChange(of: currentIndex) { _, index in
                withAnimation(AppTheme.Motion.standard) { proxy.scrollTo(index, anchor: .center) }
            }
        }
        .frame(height: Self.height)
        .background(pageColor)
        .overlay(alignment: .top) { Hairline() }
        // Whole width, then the column's room taken off inside: a scroll
        // view that touches a safe area runs its content under it.
        .ignoresSafeArea(.container, edges: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Filmstrip"))
    }
}

/// One thumbnail: the grid's fast local rendition (never a download), a
/// grey tile until it comes or when the photo is a file without one.
private struct ViewerFilmstripCell: View {
    @Environment(\.theme) private var theme
    let source: any PhotoBrowsingSource
    let assets: ViewerFilmstripAssets
    let index: Int
    let count: Int
    let isCurrent: Bool
    /// The page's colour, between the amber ring and the photo.
    let ringGap: Color
    let select: (Int) -> Void

    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?

    private var photoId: String? { source.photoId(at: index) }

    var body: some View {
        Button {
            select(index)
        } label: {
            ZStack {
                theme.fill
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .frame(width: ViewerFilmstrip.cellSide, height: ViewerFilmstrip.cellSide)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
            .overlay {
                // A 2pt ring of the page's colour inside the selection ring,
                // so the ring reads against any photo.
                if isCurrent {
                    RoundedRectangle.app(AppTheme.Radius.sm - 2)
                        .strokeBorder(ringGap, lineWidth: 2)
                        .padding(2)
                }
            }
            .selectionRing(isCurrent, radius: AppTheme.Radius.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(Text("\(index + 1) of \(count)", comment: "iPad viewer filmstrip: which photo of the grid a thumbnail is, e.g. 12 of 112"))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .task(id: photoId) { load() }
        // Same photo, new picture (Revert to Original).
        .onReceive(NotificationCenter.default.publisher(for: .photoPictureChanged)) { note in
            if note.object as? String == photoId { load() }
        }
        .onDisappear { cancel() }
    }

    private func load() {
        cancel()
        image = nil
        guard let id = photoId, let asset = assets.asset(id, in: source) else { return }
        let side = ViewerFilmstrip.cellSide * displayScale
        request = photoLibrary.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            contentMode: .aspectFill,
            allowNetwork: false
        ) { delivered in
            // A late answer for a cell that has since moved on is dropped.
            guard source.photoId(at: index) == id, let delivered else { return }
            image = delivered
        }
    }

    private func cancel() {
        if let request { photoLibrary.cancelThumbnailRequest(request) }
        request = nil
    }
}
/// The filmstrip's assets, kept while it is on screen and dropped past a
/// few hundred (a long flick across 55,000 photos keeps only the latest).
@MainActor
final class ViewerFilmstripAssets {
    private var assets: [String: PHAsset] = [:]

    func asset(_ id: String, in source: any PhotoBrowsingSource) -> PHAsset? {
        if let asset = assets[id] { return asset }
        guard let asset = source.asset(for: id) else { return nil }
        if assets.count >= 400 { assets.removeAll(keepingCapacity: true) }
        assets[id] = asset
        return asset
    }
}
#endif
