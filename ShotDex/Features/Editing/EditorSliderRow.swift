import SwiftUI
import UIKit
import ShotDexKit

/// The catalog-driven wrapper for a `PhotoAdjustmentKind` row: it reads the kind's
/// range, identity, bipolarity, colour track, and formatted value, then hands them
/// to the one `EditorValueSlider`.
struct EditorSliderRow: View {
    let kind: PhotoAdjustmentKind
    let value: Double
    /// Replaces the catalog's reading — the RAW white balance in Kelvin.
    var valueText: String?
    let isActive: Bool
    let onBeginDrag: () -> Void
    let onDrag: (Double) -> Void
    let onEndDrag: (Double, Double, Bool) -> Void
    let onReset: () -> Void
    let onEditValue: () -> Void

    var body: some View {
        let identity = PhotoAdjustments()[kind]
        EditorValueSlider(
            label: EditorAdjustmentCatalog.shortTitle(of: kind),
            value: value,
            range: EditorAdjustmentCatalog.sliderRange(of: kind),
            valueText: valueText ?? EditorAdjustmentCatalog.displayText(value, of: kind),
            isActive: isActive,
            anchor: identity,
            showsAnchorNotch: EditorAdjustmentCatalog.isBipolar(kind),
            detent: identity,
            trackGradient: EditorTheme.troughGradient(for: kind),
            showsTrailOverGradient: !EditorTheme.troughIsNeutralAtAnchor(for: kind),
            accessibilityName: EditorAdjustmentCatalog.accessibilityName(of: kind),
            restValue: identity,
            onBeginDrag: onBeginDrag,
            onDrag: onDrag,
            onEndDrag: onEndDrag,
            onReset: onReset,
            onEditValue: onEditValue
        )
    }
}

/// A two-finger tap anywhere on the photo, which is how Lightroom and Procreate
/// both spell Undo.
///
/// It exists because on a phone the undo disc is in the band's top-left corner —
/// the one place a right thumb cannot reach without regripping — while the whole
/// working surface (panel, wheel, Save) is glued to the bottom 264pt, and the
/// only other route was ⌘Z on a keyboard the phone does not have.
///
/// The recogniser is installed on the **superview**, not on this zero-sized view,
/// because a `.background` view that swallowed touches would take them from the
/// stage. `cancelsTouchesInView = false` and simultaneous recognition keep every
/// other gesture — pinch, pan, the hold-to-compare, the paint layer — working
/// exactly as before; a two-finger *tap* needs both touches down and up in place,
/// so a pinch (which moves) never satisfies it.
struct EditorTwoFingerTapCatcher: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        context.coordinator.attach(from: view)
        return view
    }

    func updateUIView(_: UIView, context: Context) {
        context.coordinator.action = action
    }

    static func dismantleUIView(_: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var action: () -> Void
        private weak var host: UIView?
        private var recognizer: UITapGestureRecognizer?

        init(action: @escaping () -> Void) {
            self.action = action
        }

        /// Installs on the editor's own hosting view — the top of the chain
        /// below the window — rather than on this zero-sized carrier or its
        /// immediate parent, either of which can be laid out to nothing.
        ///
        /// That means the tap is live over the panel as well as the photo,
        /// which is what Procreate does and is the point: undo should not
        /// depend on where the hand happens to be. It retries because a
        /// representable's view is not in the hierarchy when `makeUIView`
        /// returns, and one run-loop hop is not always enough.
        func attach(from view: UIView, attempt: Int = 0) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                guard let host = Self.hostingAncestor(of: view) else {
                    guard attempt < 5 else { return }
                    self.attach(from: view, attempt: attempt + 1)
                    return
                }
                let tap = UITapGestureRecognizer(target: self, action: #selector(self.handleTap))
                tap.numberOfTouchesRequired = 2
                tap.numberOfTapsRequired = 1
                tap.cancelsTouchesInView = false
                tap.delaysTouchesBegan = false
                tap.delaysTouchesEnded = false
                tap.delegate = self
                host.addGestureRecognizer(tap)
                self.host = host
                self.recognizer = tap
            }
        }

        private static func hostingAncestor(of view: UIView) -> UIView? {
            var candidate: UIView? = view.superview
            var best: UIView?
            while let current = candidate, !(current is UIWindow) {
                best = current
                candidate = current.superview
            }
            return best
        }

        func detach() {
            if let recognizer { host?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            host = nil
        }

        @objc private func handleTap() {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            action()
        }

        func gestureRecognizer(
            _: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
