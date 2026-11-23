import AppKit
import SwiftUI

/// What a narrow main window changes (FS-18.01 §4): under **1100pt** the
/// editor's tools turn into icons and its inspector lies over the photo's
/// right edge instead of taking width from it; the culling pass shows its
/// Loupe · Grid picker and Show ▾ as icons, so Move N Rejected… keeps its
/// place in the toolbar at the 1024 minimum.
enum MacCompactLayout {
    /// Under this window width (frame, not view) the pages fold.
    static let width: Double = 1100

    /// The window is measured (non-zero) and narrower than `width`.
    static func isCompact(windowWidth: Double) -> Bool {
        windowWidth > 0 && windowWidth < width
    }

    /// The editor's photo fits beside the overlaid inspector (instead of
    /// keeping the canvas's whole width under it) when a narrow window has the
    /// inspector open and the tool works on the photo itself — Crop's handles,
    /// a mask brush, a heal spot, a stroke, the eyedropper. Adjust only reads
    /// the photo: it keeps its width (AC-4).
    static func editorPhotoFitsBesideInspector(isCompact: Bool, showsInspector: Bool,
                                               toolWorksOnPhoto: Bool) -> Bool {
        isCompact && showsInspector && toolWorksOnPhoto
    }
}

/// The smallest a window goes, as a **frame** — title bar and toolbar
/// included, the way the boards draw the window (FS-18.01 §4: Library and
/// Editor 1024×700, `MAC_VideoStudioCompact` 1180×760). SwiftUI's minimum
/// is the content's, so the chrome above the content is taken off it.
enum MacWindowMinimum {
    /// The content height that gives a frame `frameHeight` tall over `chrome`
    /// points of title bar and toolbar (0 before the window is measured: the
    /// content alone then holds the whole minimum, the chrome's height too tall —
    /// 52pt on the main window — until the first read a moment later).
    static func contentHeight(frameHeight: CGFloat, chrome: CGFloat) -> CGFloat {
        max(0, frameHeight - max(0, chrome))
    }
}

extension View {
    /// The window this view fills stops shrinking at `size`, frame included.
    func macWindowFrameMinimum(_ size: CGSize) -> some View {
        modifier(MacWindowFrameMinimumModifier(size: size))
    }
}

private struct MacWindowFrameMinimumModifier: ViewModifier {
    let size: CGSize
    /// Title bar + toolbar above the content, read off the window.
    @State private var chrome: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .frame(minWidth: size.width,
                   minHeight: MacWindowMinimum.contentHeight(frameHeight: size.height, chrome: chrome))
            .background(MacWindowChromeReader { measured in
                if abs(measured - chrome) > 0.5 { chrome = measured }
            })
    }
}

/// Reads how tall the window's chrome is (frame minus the content layout
/// rect) and again whenever that changes — a toolbar shown or hidden.
private struct MacWindowChromeReader: NSViewRepresentable {
    let changed: (CGFloat) -> Void

    func makeNSView(context: Context) -> Reader { Reader(changed: changed) }
    func updateNSView(_ view: Reader, context: Context) { view.changed = changed }

    final class Reader: NSView {
        var changed: (CGFloat) -> Void
        private var observation: NSKeyValueObservation?
        private var tokens: [NSObjectProtocol] = []

        init(changed: @escaping (CGFloat) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// Invisible: clicks go through to the controls drawn over it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { return }
            report(window)
            observation = window.observe(\.contentLayoutRect) { [weak self] window, _ in
                DispatchQueue.main.async { self?.report(window) }
            }
            // Full screen and the end of a live resize settle frame and layout rect
            // together; read again then, so a value caught mid-transition never sticks.
            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
                         NSWindow.didEndLiveResizeNotification] {
                tokens.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                    guard let window = note.object as? NSWindow else { return }
                    MainActor.assumeIsolated { self?.report(window) }
                })
            }
        }

        deinit { tokens.forEach(NotificationCenter.default.removeObserver) }

        private func report(_ window: NSWindow) {
            let chrome = window.frame.height - window.contentLayoutRect.height
            // Async: never change SwiftUI state inside its own layout pass.
            DispatchQueue.main.async { [weak self] in self?.changed(chrome) }
        }
    }
}
