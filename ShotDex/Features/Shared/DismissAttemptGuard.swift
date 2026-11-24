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
        controller.onAttempt = onAttempt
        controller.install()
        // SwiftUI applies `interactiveDismissDisabled` to the presentation in
        // the same update and may hand it its own delegate after this runs:
        // look again once that update is over.
        DispatchQueue.main.async { [weak controller] in controller?.install() }
    }

    final class Controller: UIViewController {
        var onAttempt: () -> Void = {}
        private var proxy: DelegateProxy?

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
            if let proxy, presentation.delegate === proxy {
                proxy.onAttempt = { [weak self] in self?.onAttempt() }
                return
            }
            let wrapped = DelegateProxy(original: presentation.delegate)
            wrapped.onAttempt = { [weak self] in self?.onAttempt() }
            proxy = wrapped
            presentation.delegate = wrapped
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
