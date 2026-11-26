import SwiftUI
import UIKit
import VisionKit

/// UIScrollView-backed zoomable image: pinch-to-zoom + double-tap zoom.
/// Optionally participates in a `CompareScrollSynchronizer` group so zoom and pan
/// mirror across panes (compare screen).
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    var sync: CompareScrollSynchronizer?
    var paneIndex: Int = 0
    /// Fires at the beginning of a user pinch, before the first scale update.
    /// Detail uses it to start the full-original request reliably.
    var onZoomStart: (() -> Void)?
    /// Reports the current zoom scale on every zoom change — lets a host
    /// (the detail pager) disable swipe-down-dismiss while zoomed in.
    var onZoomChange: ((CGFloat) -> Void)?
    /// The part of the photo on screen, in unit coordinates of the photo,
    /// on every zoom and pan; `nil` at Fit. Only called when it changes.
    /// For Match iPad Zoom on the external screen (FS-26 §4).
    var onVisibleRegionChange: ((CGRect?) -> Void)?
    /// Runs Live Text over the displayed image and lets the user select, copy,
    /// translate and look up what it finds — and, from the same analysis, lift
    /// the subject out of the background by pressing and holding it.
    ///
    /// Off by default and driven from the viewer's ⋯ menu for two reasons: the
    /// analysis decodes and scans the image, which is wasted work on the vast
    /// majority of photos; and an active text interaction competes with the
    /// pager's own swipe and the scroll view's pinch.
    var isLiveTextActive: Bool = false
    /// Renders an HDR photo at its real brightness rather than tone-mapped to
    /// the standard range. Off by default and switchable in Settings, because
    /// an HDR frame next to standard chrome makes the chrome look grey, and on
    /// some displays it is simply uncomfortable.
    var showsFullHDR: Bool = false
    /// Press-and-hold, reported as it starts and ends, for "show me the
    /// original". A UIKit recognizer rather than a SwiftUI gesture: a SwiftUI
    /// `LongPressGesture` laid over this view never fires, because the content
    /// it would cover is hosted inside a `UIScrollView` (the same wall the
    /// timeline drag and the grid scrubber hit).
    var onHoldChange: ((Bool) -> Void)?
    /// A plain tap on the photo, for a host that treats the frame itself as a
    /// control — the compare screen's "tap the photo to pick it". A UIKit
    /// recognizer for the same reason `onHoldChange` is one, and it waits for
    /// the double-tap to fail so picking a photo never fights zooming into it.
    var onSingleTap: (() -> Void)?
    /// Requires two fingers to pan the zoomed image, leaving one-finger drags
    /// to whatever scrolls around this view.
    ///
    /// For the compare screen, where the cards live in a scrolling column. With
    /// one-finger pan, a card zoomed past 1x eats every drag that starts on it
    /// — and on a phone one card is most of the screen, so zooming in to judge
    /// a detail is also how the list stops scrolling. Splitting by finger count
    /// costs nothing to learn here, because zoom and pan are mirrored across
    /// every card at once: they are the comparison's view state, not one
    /// photo's, and the second finger is already down from the pinch.
    var panRequiresTwoFingers: Bool = false
    /// Bumped by a host to zoom the way a double tap does — in, centred, or
    /// back to fit. The culling pass's `Z` key (FS-01.12b §2).
    var zoomToggleToken: Int = 0
    /// Swipes on the photo at fit, as UIKit recognizers for the reason the
    /// hold is one. Off while zoomed, where a drag pans. The culling pass
    /// flags and pages with them (FS-01.12b §5).
    var onSwipe: ((CullGesturePolicy.Swipe) -> Void)?
    /// How far a pinch may go.
    var maximumZoomScale: CGFloat = 5

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = maximumZoomScale
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.contentInsetAdjustmentBehavior = .never
        // At 1x, horizontal movement belongs to the outer photo pager. Pinch
        // remains active because UIScrollView has a separate pinch recognizer.
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.panGestureRecognizer.minimumNumberOfTouches =
            panRequiresTwoFingers ? 2 : 1

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.preferredImageDynamicRange = showsFullHDR ? .high : .standard
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        context.coordinator.imageView = imageView
        context.coordinator.sync = sync
        context.coordinator.onZoomStart = onZoomStart
        context.coordinator.onZoomChange = onZoomChange
        context.coordinator.onVisibleRegionChange = onVisibleRegionChange
        sync?.register(scrollView, at: paneIndex)

        if ImageAnalyzer.isSupported {
            let interaction = ImageAnalysisInteraction()
            interaction.preferredInteractionTypes = []
            imageView.addInteraction(interaction)
            imageView.isUserInteractionEnabled = true
            context.coordinator.analysisInteraction = interaction
        }

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap)
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)
        context.coordinator.singleTapRecognizer = singleTap

        let hold = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleHold(_:))
        )
        hold.minimumPressDuration = 0.35
        // Runs beside the scroll view's own recognizers rather than instead of
        // them: a hold that swallowed the pinch would make an edited photo
        // impossible to zoom.
        hold.delegate = context.coordinator
        hold.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(hold)
        context.coordinator.holdRecognizer = hold

        for direction in [UISwipeGestureRecognizer.Direction.up, .down, .left, .right] {
            let swipe = UISwipeGestureRecognizer(
                target: context.coordinator,
                action: #selector(Coordinator.handleSwipe(_:))
            )
            swipe.direction = direction
            swipe.isEnabled = onSwipe != nil
            scrollView.addGestureRecognizer(swipe)
            context.coordinator.swipeRecognizers.append(swipe)
        }

        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        scrollView.maximumZoomScale = maximumZoomScale
        context.coordinator.imageView?.image = image
        context.coordinator.imageView?.preferredImageDynamicRange =
            showsFullHDR ? .high : .standard
        context.coordinator.onZoomStart = onZoomStart
        context.coordinator.onZoomChange = onZoomChange
        context.coordinator.onVisibleRegionChange = onVisibleRegionChange
        context.coordinator.setLiveTextActive(isLiveTextActive, for: image)
        context.coordinator.onHoldChange = onHoldChange
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onSwipe = onSwipe
        context.coordinator.updateSwipeRecognizers(scrollView)
        scrollView.panGestureRecognizer.minimumNumberOfTouches =
            panRequiresTwoFingers ? 2 : 1
        context.coordinator.singleTapRecognizer?.isEnabled = onSingleTap != nil
        if zoomToggleToken != context.coordinator.zoomToggleToken {
            context.coordinator.zoomToggleToken = zoomToggleToken
            let center = CGPoint(
                x: (context.coordinator.imageView?.bounds.midX ?? 0),
                y: (context.coordinator.imageView?.bounds.midY ?? 0)
            )
            context.coordinator.toggleZoom(scrollView, at: center)
        }
        // Live Text owns press-and-hold while it is on: that is how a subject
        // is lifted out of the picture.
        context.coordinator.holdRecognizer?.isEnabled =
            onHoldChange != nil && !isLiveTextActive
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var onHoldChange: ((Bool) -> Void)?
        weak var holdRecognizer: UILongPressGestureRecognizer?
        var onSingleTap: (() -> Void)?
        weak var singleTapRecognizer: UITapGestureRecognizer?
        var zoomToggleToken = 0
        var onSwipe: ((CullGesturePolicy.Swipe) -> Void)?
        var swipeRecognizers: [UISwipeGestureRecognizer] = []

        @objc func handleSwipe(_ recognizer: UISwipeGestureRecognizer) {
            let swipe: CullGesturePolicy.Swipe = switch recognizer.direction {
            case .up: .up
            case .down: .down
            case .left: .left
            default: .right
            }
            onSwipe?(swipe)
        }

        /// Swipes only at fit: zoomed in, the pan owns every drag.
        func updateSwipeRecognizers(_ scrollView: UIScrollView) {
            let atFit = scrollView.zoomScale / max(scrollView.minimumZoomScale, 0.001) <= CullGesturePolicy.fitTolerance
            for recognizer in swipeRecognizers {
                recognizer.isEnabled = onSwipe != nil && atFit
            }
        }

        @objc func handleSingleTap() {
            onSingleTap?()
        }

        @objc func handleHold(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                onHoldChange?(true)
            case .ended, .cancelled, .failed:
                onHoldChange?(false)
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer === holdRecognizer
        }

        weak var imageView: UIImageView?
        var analysisInteraction: ImageAnalysisInteraction?
        /// Cutout of everything the analyser considers a subject, for
        /// "Copy Subject". Nil until Live Text has been switched on and the
        /// analysis has landed.
        func copySubjectToPasteboard() async -> Bool {
            guard let interaction = analysisInteraction,
                  interaction.analysis != nil
            else { return false }
            let subjects = await interaction.subjects
            guard !subjects.isEmpty,
                  let cutout = try? await interaction.image(for: subjects)
            else { return false }
            UIPasteboard.general.image = cutout
            return true
        }

        /// Identity of the image the current analysis belongs to, so paging to
        /// another photo does not leave the previous photo's text boxes behind.
        private var analyzedImage: UIImage?
        private var analysisTask: Task<Void, Never>?
        var sync: CompareScrollSynchronizer?
        var onZoomStart: (() -> Void)?
        var onZoomChange: ((CGFloat) -> Void)?
        var onVisibleRegionChange: ((CGRect?) -> Void)?
        /// The region last reported, so a scroll that moves nothing (or a
        /// zoom at Fit) does not report again.
        private var reportedRegion: CGRect?
        private var hasReportedRegion = false

        /// Reports the visible part of the photo when it changed.
        func reportVisibleRegion(_ scrollView: UIScrollView) {
            guard let onVisibleRegionChange, let image = imageView?.image else { return }
            let region = ExternalZoomMapping.visibleRegion(
                imageSize: image.size,
                viewport: scrollView.bounds.size,
                zoomScale: scrollView.zoomScale / max(scrollView.minimumZoomScale, 0.001),
                contentOffset: scrollView.contentOffset
            )
            guard !hasReportedRegion || !Self.isSame(region, reportedRegion) else { return }
            hasReportedRegion = true
            reportedRegion = region
            onVisibleRegionChange(region)
        }

        /// Equal to a hundredth of a percent: sub-pixel scroll noise is not a move.
        private static func isSame(_ a: CGRect?, _ b: CGRect?) -> Bool {
            switch (a, b) {
            case (nil, nil): return true
            case let (a?, b?):
                let e: CGFloat = 0.0001
                return abs(a.minX - b.minX) < e && abs(a.minY - b.minY) < e
                    && abs(a.width - b.width) < e && abs(a.height - b.height) < e
            default: return false
            }
        }

        /// Turns Live Text on or off, analysing lazily the first time it is
        /// asked for a given image.
        @MainActor
        func setLiveTextActive(_ isActive: Bool, for image: UIImage) {
            guard let interaction = analysisInteraction else { return }
            guard isActive else {
                analysisTask?.cancel()
                analysisTask = nil
                interaction.preferredInteractionTypes = []
                interaction.analysis = nil
                analyzedImage = nil
                return
            }
            guard analyzedImage !== image else {
                interaction.preferredInteractionTypes = .automatic
                return
            }
            analysisTask?.cancel()
            analyzedImage = image
            analysisTask = Task { [weak self] in
                let analyzer = ImageAnalyzer()
                let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
                let analysis = try? await analyzer.analyze(image, configuration: configuration)
                guard !Task.isCancelled, let self, self.analyzedImage === image else { return }
                interaction.analysis = analysis
                // `.automatic` covers text selection and subject lifting in
                // one: a long press on the subject lifts it, exactly as in
                // Photos, with no extra plumbing.
                interaction.preferredInteractionTypes = .automatic
            }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            onZoomStart?()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            sync?.mirror(from: scrollView)
            reportZoom(scrollView)
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            reportZoom(scrollView)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            sync?.mirror(from: scrollView)
            reportVisibleRegion(scrollView)
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            toggleZoom(scrollView, at: gesture.location(in: imageView))
        }

        /// In to 2.5× around `point`, or back to fit when already zoomed.
        func toggleZoom(_ scrollView: UIScrollView, at point: CGPoint) {
            if scrollView.zoomScale > scrollView.minimumZoomScale * 1.01 {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
            } else {
                let targetScale = scrollView.minimumZoomScale * 2.5
                let size = CGSize(
                    width: scrollView.bounds.width / targetScale,
                    height: scrollView.bounds.height / targetScale
                )
                let rect = CGRect(
                    x: point.x - size.width / 2,
                    y: point.y - size.height / 2,
                    width: size.width,
                    height: size.height
                )
                scrollView.zoom(to: rect, animated: true)
            }
        }

        private func reportZoom(_ scrollView: UIScrollView) {
            let normalized = scrollView.zoomScale / max(scrollView.minimumZoomScale, 0.001)
            // At 1x, horizontal drags belong to the outer page controller.
            // Once the user zooms further, enable this inner pan so they can
            // inspect the image.
            scrollView.panGestureRecognizer.isEnabled = normalized > 1.01
            updateSwipeRecognizers(scrollView)
            onZoomChange?(normalized)
            reportVisibleRegion(scrollView)
        }
    }
}
