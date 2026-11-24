import SwiftUI
import UIKit

/// Ties a photo grid to the viewer it opens, for the Photos-style zoom
/// (FS-02 §8 D5): the viewer grows out of the tapped tile and, closed,
/// shrinks back into the tile of the photo it ended on — scrolled into view
/// first if it is not on screen.
///
/// The grid registers how to find a tile and how to bring one into view; the
/// viewer reports the photo it is on. Nothing here holds photos.
@MainActor
@Observable
final class PhotoViewerLink {
    /// The photo the viewer is on now; nil while no viewer is open.
    private(set) var currentAssetId: String?
    /// Bumped when the grid moved (scroll, reload) so the source frame is read again.
    private(set) var layoutVersion = 0

    @ObservationIgnored var frameProvider: ((String) -> CGRect?)?
    @ObservationIgnored var revealer: ((String) -> Void)?
    /// Scrolls the grid so the photo's row is at the top (Go to Date…).
    @ObservationIgnored var jumper: ((String) -> Void)?

    /// Where the user left the Library's grid or list — the photo in the
    /// middle of the screen when a scroll came to rest — so Grid ↔ List
    /// lands on the same photos (FS-21.02 §1, row 22f4). Nil while the view
    /// sits at its newest end (where both open).
    @ObservationIgnored var placeId: String?
    /// Puts a photo in the middle of the grid or the list now showing;
    /// false while that view has no height or rows yet.
    @ObservationIgnored var placer: ((String) -> Bool)?

    /// Grid ↔ List: the new view back on the photos the old one showed —
    /// asked again for a few frames until it has laid out.
    func restorePlace() async {
        guard let placeId else { return }
        for _ in 0..<20 {
            if placer?(placeId) == true { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Go to Date…: the photo's row at the top of the grid, no viewer involved.
    func jump(to assetId: String) { jumper?(assetId) }

    /// The viewer moved to `assetId`: its tile is scrolled into view (hidden
    /// behind the viewer, so no one sees it move) and becomes the zoom target.
    func focus(on assetId: String) {
        guard assetId != currentAssetId else { return }
        revealer?(assetId)
        currentAssetId = assetId
        layoutVersion &+= 1
    }

    func clear() { currentAssetId = nil }

    /// The tile's frame in window coordinates, or nil when it has none.
    func sourceFrame(for assetId: String?) -> CGRect? {
        _ = layoutVersion
        guard let assetId else { return nil }
        return frameProvider?(assetId)
    }
}

extension EnvironmentValues {
    /// The viewer was pushed in the iPad frame's content column (FS-21.02 §3,
    /// K4) rather than covering the window: the navigation bar's Back is its
    /// Close, and its actions ride the toolbar instead of the bottom bar.
    @Entry var isViewerInFrame = false
    /// The frame's shape around a pushed viewer: its inspector is a column
    /// when pinned, the 576pt sheet between 700 and 1099pt (row 22f2). Its
    /// own entry, so the viewer does not re-render with every `ShellContext`.
    @Entry var viewerFrameLayout: ShellLayout? = nil
}

private struct PhotoViewerLinkKey: EnvironmentKey {
    static let defaultValue: PhotoViewerLink? = nil
}

extension EnvironmentValues {
    /// The grid link of the screen that opened this viewer, if any.
    var photoViewerLink: PhotoViewerLink? {
        get { self[PhotoViewerLinkKey.self] }
        set { self[PhotoViewerLinkKey.self] = newValue }
    }
}

extension View {
    /// `fullScreenCover(item:)` for the photo viewer, zooming from and back
    /// to the grid tile on iOS 18 and later; iOS 17 keeps the plain cover.
    /// In the iPad frame (FS-21.02 §3, K4) the viewer is **pushed** in the
    /// content column instead, with the same zoom from and back to the tile;
    /// the frame hides the sidebar while it is open (`ShellViewerPresence`).
    func photoViewerCover<Content: View>(
        item: Binding<PhotoViewerTarget?>,
        link: PhotoViewerLink,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (PhotoViewerTarget) -> Content
    ) -> some View {
        modifier(PhotoViewerCoverModifier(item: item, link: link, onDismiss: onDismiss, coverContent: content))
    }
}

private struct PhotoViewerCoverModifier<CoverContent: View>: ViewModifier {
    @Binding var item: PhotoViewerTarget?
    let link: PhotoViewerLink
    let onDismiss: (() -> Void)?
    let coverContent: (PhotoViewerTarget) -> CoverContent
    @Namespace private var zoom
    @Environment(\.shellContext) private var shellContext
    /// This screen's claim on the frame's viewer slot; let go when the
    /// viewer closes or this screen goes (`ViewerLease`).
    @State private var lease = ViewerLease()

    private static var sourceID: String { "photo-viewer-source" }

    func body(content: Content) -> some View {
        if let shellContext {
            pushed(content, presence: shellContext.viewer, layout: shellContext.layout)
        } else if #available(iOS 18.0, *) {
            content
                .overlay { source }
                .fullScreenCover(item: $item, onDismiss: dismissed) { target in
                    coverContent(target)
                        .environment(\.photoViewerLink, link)
                        .navigationTransition(.zoom(sourceID: Self.sourceID, in: zoom))
                        // The zoom's own drag-to-dismiss takes any direction,
                        // and on a freshly opened photo it won the first
                        // rightward swipe from the pager: swiping back to the
                        // previous photo closed the viewer. The viewer's own
                        // swipe-down closes it, and still zooms back to the tile.
                        .interactiveDismissDisabled()
                        // Clear, so the grid shows through while a
                        // swipe-down fades the viewer's own background (§8 D2).
                        .presentationBackground(.clear)
                }
        } else {
            content
                .fullScreenCover(item: $item, onDismiss: dismissed) { target in
                    coverContent(target)
                        .environment(\.photoViewerLink, link)
                        .presentationBackground(.clear)
                }
        }
    }

    private func dismissed() {
        link.clear()
        onDismiss?()
    }

    /// The frame's way: a push in the content column's stack, zooming out of
    /// the tile on iOS 18 and later. The zoom's own drag-to-dismiss is off
    /// as on the cover (it took the first swipe back to the previous photo),
    /// and so are the stack's edge and content swipes — on photo 1 a swipe
    /// right popped the viewer (22f R1). Back, Esc, ⌘[ and the viewer's own
    /// swipe down close it.
    @ViewBuilder
    private func pushed(_ content: Content, presence: ShellViewerPresence, layout: ShellLayout) -> some View {
        content
            .overlay {
                if #available(iOS 18.0, *) { source }
            }
            .navigationDestination(item: $item) { target in
                coverContent(target)
                    .environment(\.photoViewerLink, link)
                    .environment(\.isViewerInFrame, true)
                    .environment(\.shellViewer, presence)
                    .environment(\.viewerFrameLayout, layout)
                    .modifier(ZoomPushTransition(sourceID: Self.sourceID, namespace: zoom))
                    .disablesBackSwipe(true)
                    // `interactiveDismissDisabled` is the cover's; a push's
                    // zoom brings drag-to-dismiss recognizers of its own,
                    // which took a swipe right on photo 1 (measured 22f1 R1).
                    .background(ZoomDismissGestureDisabler())
                    // The grid forgets the photo once the pop has run: done
                    // as it starts, the zoom lost the tile it shrinks into
                    // (22f1 R1). A cover of the viewer's own (the editor)
                    // also hides it, with the viewer still open.
                    .onDisappear {
                        if item == nil { dismissed() }
                    }
            }
            .onChange(of: item?.id, initial: true) { old, new in
                if new != nil, old == nil || lease.id == nil {
                    lease.begin(in: presence) { item = nil }
                } else if new == nil, old != nil {
                    lease.end()
                }
            }
    }

    /// An empty view laid over the tile the zoom starts from or ends on.
    @available(iOS 18.0, *)
    @ViewBuilder private var source: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            if let frame = link.sourceFrame(for: link.currentAssetId ?? item?.id) {
                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .matchedTransitionSource(id: Self.sourceID, in: zoom)
                    .position(x: frame.midX - origin.x, y: frame.midY - origin.y)
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The zoom from the tile on a push (iOS 18 and later); a plain push before.
private struct ZoomPushTransition: ViewModifier {
    let sourceID: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            content
        }
    }
}

/// A screen's claim on the frame's one viewer slot. Ended when its viewer
/// closes — and, as a last resort, when the screen itself is torn down with
/// the viewer still up (a row change, a reset stack, a rotation that
/// rebuilds the columns), which no `onChange` of that screen would see.
private final class ViewerLease {
    private(set) var id: UUID?
    private weak var presence: ShellViewerPresence?

    @MainActor
    func begin(in presence: ShellViewerPresence, close: @escaping () -> Void) {
        let id = UUID()
        self.id = id
        self.presence = presence
        presence.open(id, close: close)
    }

    @MainActor
    func end() {
        if let id { presence?.ended(id) }
        id = nil
    }

    deinit {
        guard let id else { return }
        let presence = presence
        Task { @MainActor in presence?.ended(id) }
    }
}

/// Turns off the zoom transition's own drag-and-pinch-to-dismiss on the
/// pushed viewer. SwiftUI offers no switch for it on a push (on the cover it
/// is `interactiveDismissDisabled`), and UIKit's `interactiveDismissShouldBegin`
/// needs the source view SwiftUI keeps to itself, so the recognizers the
/// transition installs — driven by its dismiss interactions — are found on
/// the page's controller and its ancestors up to the stack, and given back
/// when the page goes. The viewer's own swipe down, Back, Esc and ⌘[ close it.
private struct ZoomDismissGestureDisabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private var disabled: [UIGestureRecognizer] = []

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            disableZoomDismiss()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            disabled.forEach { $0.isEnabled = true }
            disabled = []
        }

        /// Measured on iOS 26.5 (22f1 R1): the zoom adds three to the page's
        /// hosting view — an edge pan, a content swipe and a pinch, each
        /// driven by a `_U…DismissSubInteraction`. Matched by that suffix so a
        /// renamed recognizer class still counts.
        static func isZoomDismiss(name: String, driver: String) -> Bool {
            driver.hasSuffix("DismissSubInteraction") || name.localizedCaseInsensitiveContains("zoom")
        }

        private func disableZoomDismiss() {
            guard let navigation = navigationController else { return }
            var page: UIViewController = self
            while let parent = page.parent, parent !== navigation { page = parent }
            var view: UIView? = page.view
            while let current = view {
                for recognizer in current.gestureRecognizers ?? [] {
                    let name = String(describing: type(of: recognizer))
                    let driver = recognizer.delegate.map { String(describing: type(of: $0)) } ?? "-"
                    guard recognizer.isEnabled,
                          Self.isZoomDismiss(name: name, driver: driver)
                    else { continue }
                    recognizer.isEnabled = false
                    disabled.append(recognizer)
                }
                if current === navigation.view { break }
                view = current.superview
            }
        }
    }
}
