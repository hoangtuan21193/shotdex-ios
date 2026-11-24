#if os(iOS)
import SwiftUI
import UIKit

extension View {
    /// Keeps a sheet open while it holds unsaved work and says when someone
    /// tried to close it (FS-01.05b §4): a swipe down, or a tap outside a form
    /// sheet on an iPad, bounces the sheet back and runs `onAttempt` — where
    /// the caller asks Discard Changes?. `.interactiveDismissDisabled` alone
    /// blocks the gesture without telling anyone, so the sheet just felt stuck.
    func dismissAttemptGuard(_ isGuarded: Bool, onAttempt: @escaping () -> Void) -> some View {
        interactiveDismissDisabled(isGuarded)
            .background {
                DismissAttemptObserver(isGuarded: isGuarded, onAttempt: onAttempt)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
    }
}

/// Reaches the presentation controller of the sheet it sits in and wraps its
/// delegate — SwiftUI's own, which it still needs for `isPresented` and for
/// `interactiveDismissDisabled` — so every call goes on to SwiftUI and only
/// `presentationControllerDidAttemptToDismiss` is heard here as well.
private struct DismissAttemptObserver: UIViewControllerRepresentable {
    /// Read so the observer updates when the guard flips — the moment
    /// SwiftUI sets the sheet's delegate again.
    let isGuarded: Bool
    let onAttempt: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        // Re-checked on every update (SwiftUI may set its delegate again when
        // `interactiveDismissDisabled` flips); `install` waits until the
        // controller sits inside the sheet, or `presentationController` would
        // make one of its own.
        controller.isGuarded = isGuarded
        controller.onAttempt = onAttempt
        controller.install()
        // SwiftUI applies `interactiveDismissDisabled` to the presentation in
        // the same update and may hand it its own delegate after this runs:
        // look again once that update is over.
        DispatchQueue.main.async { [weak controller] in controller?.install() }
    }

    final class Controller: UIViewController {
        var onAttempt: () -> Void = {} {
            didSet { gestureListener.onAttempt = { [weak self] in self?.attempted() } }
        }
        var isGuarded = false
        private var proxy: DelegateProxy?
        /// The sheet's own swipe and the dimmed backdrop's tap, heard
        /// directly: on iPadOS 26 the presentation's delegate was never asked
        /// (row 22c, measured by log), so the alert only came from Cancel.
        private let gestureListener = GestureListener()
        private var lastAttempt = Date.distantPast

        /// One alert per attempt, whichever way it was heard first.
        private func attempted() {
            guard isGuarded, Date().timeIntervalSince(lastAttempt) > 0.6 else { return }
            lastAttempt = Date()
            onAttempt()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        /// Wraps the delegate once, and again if SwiftUI set its own back.
        func install() {
            guard viewIfLoaded?.window != nil, parent != nil else { return }
            // The sheet's own controller is the top of this one's parents;
            // asked of a child, `presentationController` can answer with a
            // fresh one that no gesture ever reaches.
            var root: UIViewController = self
            while let parent = root.parent { root = parent }
            guard let presentation = root.presentationController ?? root.popoverPresentationController else { return }
            gestureListener.attach(to: presentation)
            if let proxy, presentation.delegate === proxy {
                proxy.onAttempt = { [weak self] in self?.attempted() }
                return
            }
            let wrapped = DelegateProxy(original: presentation.delegate)
            wrapped.onAttempt = { [weak self] in self?.attempted() }
            proxy = wrapped
            presentation.delegate = wrapped
        }
    }

    /// Adds itself as a second target of the sheet's pan (on the presented
    /// view) and of the backdrop's tap (the container's other views) — public
    /// `addTarget`, the system's recognisers keep doing their own work. With
    /// `interactiveDismissDisabled` the pan bounces the sheet back; a pan that
    /// ended a good way down, or a tap on the backdrop, is an attempt to close.
    final class GestureListener: NSObject {
        var onAttempt: () -> Void = {}
        private var attached: [ObjectIdentifier: UIGestureRecognizer] = [:]
        /// The sheet whose travel a pan is judged by.
        private weak var sheet: UIView?

        /// How far the sheet itself has to give under a swipe (it only
        /// rubber-bands while the guard is on) to count as "close this".
        private static let swipeDistance: CGFloat = 24

        func attach(to presentation: UIPresentationController) {
            guard let presented = presentation.presentedView, let container = presentation.containerView else { return }
            sheet = presented
            // The sheet's pan sits on the presented view or on a wrapper of
            // it (iPadOS 26: the swipe went unheard with the presented view
            // alone, route s41a) — every pan from it up to the container.
            var view: UIView? = presented
            while let current = view {
                for recognizer in current.gestureRecognizers ?? [] where recognizer is UIPanGestureRecognizer {
                    add(recognizer, action: #selector(panned(_:)))
                }
                if current === container { break }
                view = current.superview
            }
            for view in container.subviews where view !== presented && !presented.isDescendant(of: view) {
                for recognizer in view.gestureRecognizers ?? [] where recognizer is UITapGestureRecognizer {
                    add(recognizer, action: #selector(tapped(_:)))
                }
            }
        }

        private func add(_ recognizer: UIGestureRecognizer, action: Selector) {
            let key = ObjectIdentifier(recognizer)
            guard attached[key] == nil else { return }
            attached[key] = recognizer
            recognizer.addTarget(self, action: action)
        }

        /// The sheet's top when the pan began, and the lowest it got.
        private var startTop: CGFloat?
        private var deepestTop: CGFloat = 0

        /// Counts the sheet's own travel, not the finger's: the pan also
        /// runs beside a scroll inside the form, and scrolling a long form
        /// back up must not ask Discard Changes? (R1 review).
        @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let view = sheet ?? recognizer.view else { return }
            let top = view.convert(view.bounds, to: nil).minY
            switch recognizer.state {
            case .began:
                startTop = top
                deepestTop = top
            case .changed:
                deepestTop = max(deepestTop, top)
            case .ended:
                defer { startTop = nil }
                guard let startTop else { return }
                if deepestTop - startTop > Self.swipeDistance { onAttempt() }
            default:
                startTop = nil
            }
        }

        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            onAttempt()
        }

        deinit {
            for recognizer in attached.values { recognizer.removeTarget(self, action: nil) }
        }
    }

    final class DelegateProxy: NSObject, UIAdaptivePresentationControllerDelegate {
        weak var original: UIAdaptivePresentationControllerDelegate?
        var onAttempt: () -> Void = {}

        init(original: UIAdaptivePresentationControllerDelegate?) {
            self.original = original
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            original?.presentationControllerDidAttemptToDismiss?(presentationController)
            onAttempt()
        }
    }
}
#endif
