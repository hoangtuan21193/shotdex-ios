import CoreGraphics
import Foundation

/// Match iPad Zoom (FS-26 §4 Viewer row, AC-3): the part of the photo the
/// Viewer shows, as unit coordinates of the photo, and where the external
/// screen draws it. Pure geometry, so the mapping is tested without a
/// display attached.
enum ExternalZoomMapping {
    /// Below this the Viewer is at Fit (the scroll view's own 1 % tolerance,
    /// as `ZoomableImageView` reports it), and the whole photo is shown.
    static let fitTolerance: CGFloat = 1.01

    /// The part of the photo visible in the Viewer's scroll view, in unit
    /// coordinates of the photo (0…1, origin top-left), or `nil` at Fit or
    /// when the whole photo is still on screen.
    ///
    /// The Viewer's image view is the scroll view's size at zoom 1 with the
    /// photo aspect-fitted inside it; zooming scales that view by `zoomScale`
    /// and `contentOffset` scrolls it. What the user sees of it is the
    /// viewport divided back by the zoom; the letterbox around the photo is
    /// cut away, because the external screen shows the photo, not the bars.
    static func visibleRegion(
        imageSize: CGSize,
        viewport: CGSize,
        zoomScale: CGFloat,
        contentOffset: CGPoint
    ) -> CGRect? {
        guard zoomScale > fitTolerance,
              imageSize.width > 0, imageSize.height > 0,
              viewport.width > 0, viewport.height > 0 else { return nil }
        let photo = ExternalProjectionGeometry.fit(imageSize, in: CGRect(origin: .zero, size: viewport))
        let seen = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                          width: viewport.width / zoomScale, height: viewport.height / zoomScale)
        let visible = seen.intersection(photo)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return nil }
        let region = CGRect(x: (visible.minX - photo.minX) / photo.width,
                            y: (visible.minY - photo.minY) / photo.height,
                            width: visible.width / photo.width,
                            height: visible.height / photo.height)
        return isWhole(region) ? nil : region
    }

    /// The region the external screen draws: the Viewer's, while Match iPad
    /// Zoom is on; the whole photo when it is off. The reported region is
    /// kept either way, so turning it back on finds the same part (AC-3).
    static func drawnRegion(_ reported: CGRect?, matchesZoom: Bool) -> CGRect? {
        matchesZoom ? reported : nil
    }

    /// A region that is, within half a percent, the whole photo.
    static func isWhole(_ region: CGRect) -> Bool {
        region.width >= 0.995 && region.height >= 0.995
    }

    /// Where the external screen draws a photo of `photoSize` showing
    /// `region` (nil = whole photo) inside `bounds`.
    struct Placement: Equatable {
        /// The visible part, fitted to the screen and centred; everything
        /// outside it is black (FS-26 §4: "thừa → đen").
        var clip: CGRect
        /// The whole photo, scaled so that `region` lands exactly on `clip`.
        var imageFrame: CGRect
    }

    static func placement(photoSize: CGSize, region: CGRect?, in bounds: CGRect) -> Placement {
        guard let region = region.map(clamped), !isWhole(region) else {
            let rect = ExternalProjectionGeometry.fit(photoSize, in: bounds)
            return Placement(clip: rect, imageFrame: rect)
        }
        let part = CGRect(x: region.minX * photoSize.width, y: region.minY * photoSize.height,
                          width: region.width * photoSize.width, height: region.height * photoSize.height)
        let clip = ExternalProjectionGeometry.fit(part.size, in: bounds)
        guard part.width > 0, clip.width > 0 else { return Placement(clip: .zero, imageFrame: .zero) }
        let scale = clip.width / part.width
        return Placement(
            clip: clip,
            imageFrame: CGRect(x: clip.minX - part.minX * scale, y: clip.minY - part.minY * scale,
                               width: photoSize.width * scale, height: photoSize.height * scale)
        )
    }

    /// "Sharpen on release" (FS-26 §9): the pixel size to decode `region` of
    /// the photo at, when the display-size decode of the whole photo has too
    /// few pixels inside the region for the screen — `nil` when it has
    /// enough (within 10 %, the Viewer's own "sharp" bar). Never larger than
    /// the region's own pixels.
    static func sharpenTarget(
        photoPixels: CGSize,
        region: CGRect,
        displayPixels: CGSize,
        decodedPixels: CGSize
    ) -> CGSize? {
        let region = clamped(region)
        guard !isWhole(region), photoPixels.width > 0, decodedPixels.width > 0 else { return nil }
        let regionPixels = CGSize(width: region.width * photoPixels.width,
                                  height: region.height * photoPixels.height)
        let needed = ExternalProjectionGeometry.decodeSize(for: regionPixels, displayPixels: displayPixels)
        guard needed.width > 0 else { return nil }
        let have = region.width * decodedPixels.width
        return have >= needed.width * 0.9 ? nil : CGSize(width: needed.width.rounded(), height: needed.height.rounded())
    }

    /// `region` kept inside the photo.
    static func clamped(_ region: CGRect) -> CGRect {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let inside = region.standardized.intersection(unit)
        return inside.isNull ? unit : inside
    }
}

/// Fast paging (28d review): a photographer flicking through to find the next
/// photo must not flash every one of them on the client's screen. A page
/// change after a quiet spell goes out at once (AC-2: ≤ 300 ms); one that
/// follows another within `quiet` waits until paging has been still for
/// `settle`, and only the page it stops on is shown.
struct ExternalPagingPace: Equatable {
    /// Two page changes closer than this are "paging fast".
    var quiet: TimeInterval = 0.6
    /// How long paging must stop before the photo it stopped on is shown.
    var settle: TimeInterval = 0.4
    private var lastChange: TimeInterval?

    init(quiet: TimeInterval = 0.6, settle: TimeInterval = 0.4) {
        self.quiet = quiet
        self.settle = settle
    }

    /// A page change at `now` (seconds on any monotonic clock): how long to
    /// wait before projecting it. Zero for the first change after a pause.
    mutating func delay(forChangeAt now: TimeInterval) -> TimeInterval {
        defer { lastChange = now }
        guard let lastChange, now - lastChange < quiet else { return 0 }
        return settle
    }
}

/// Show Info (FS-26 §4, AC-4): the line under the photo on the external
/// screen — `Sony A7 IV · FE 35mm F1.4 GM · 1/250 s · f/2.8 · ISO 400`,
/// only the parts the photo has; with no camera data, the file name.
enum ExternalInfoLine {
    static func text(
        camera: String?,
        lens: String?,
        shutter: String?,
        aperture: Double?,
        iso: Int?,
        filename: String?
    ) -> String? {
        let parts = [
            trimmed(camera),
            trimmed(lens),
            trimmed(shutter).map(LibraryListColumn.shutterText),
            // A point, whatever the region: the line reads like the camera's
            // own display (and the spec), f/2.8 not f/2,8.
            aperture.flatMap { $0 > 0 ? "f/" + $0.formatted(apertureStyle) : nil },
            iso.flatMap { $0 > 0 ? "ISO \($0)" : nil },
        ].compactMap { $0 }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return trimmed(filename)
    }

    /// f/0.95 keeps its two decimals; f/2.8 one; f/8 none.
    private static let apertureStyle = FloatingPointFormatStyle<Double>.number
        .precision(.fractionLength(0...2))
        .locale(Locale(identifier: "en_US_POSIX"))

    private static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

/// The External Display menu (FS-26 §5, board `IP_ExternalDisplay` state
/// `menu`): one list for iPad, iPhone and Duo — the iPad toolbar menu and
/// the phone's ⋯ › External Display submenu (row 28f, boards
/// `PH_ExternalDisplay` / `DI_ExternalDisplay` state `submenu`) both draw
/// `sections` through `ExternalDisplayMenuRows` (AC-16).
enum ExternalDisplayMenuItem: CaseIterable, Equatable, Sendable {
    case showInfo
    case matchZoom
    case startSlideshow
    case blankDisplay

    /// Groups, in order, separated by a divider.
    static let sections: [[ExternalDisplayMenuItem]] = [[.showInfo, .matchZoom], [.startSlideshow, .blankDisplay]]

    /// The saved setting a toggle row changes: one key per row whatever the
    /// device (FS-26 §7) — `Match iPad Zoom` and `Match iPhone Zoom` are the
    /// same setting. `nil` for an action (Start Slideshow) and for Blank
    /// Display, which is session state, never saved (AC-11).
    var settingsKey: String? {
        switch self {
        case .showInfo: SettingsKeys.externalDisplayShowsInfo
        case .matchZoom: SettingsKeys.externalDisplayMatchesZoom
        case .startSlideshow, .blankDisplay: nil
        }
    }

    /// The row's words. The zoom item names the device in hand (FS-26 §5,
    /// row 28c): `Match iPad Zoom` on iPad, `Match iPhone Zoom` on iPhone and
    /// the Duo — one item, one setting key.
    func title(on handset: ExternalDisplayHandset) -> String {
        switch self {
        case .showInfo:
            String(localized: "Show Info", comment: "External Display menu: show the camera line under the photo on the external screen")
        case .matchZoom:
            switch handset {
            case .iPad:
                String(localized: "Match iPad Zoom", comment: "External Display menu: the external screen shows the part of the photo the iPad is zoomed into")
            case .iPhone:
                String(localized: "Match iPhone Zoom", comment: "External Display menu: the external screen shows the part of the photo the iPhone is zoomed into")
            }
        case .startSlideshow:
            String(localized: "Start Slideshow", comment: "External Display menu: start a slideshow from this photo")
        case .blankDisplay:
            String(localized: "Blank Display", comment: "External Display menu and key B: turn the external screen black, or show the photo again")
        }
    }
}

/// The device in hand, for the one word of the External Display menu that
/// changes with it (FS-26 §5). The iPhone Duo is an iPhone.
enum ExternalDisplayHandset: CaseIterable, Sendable {
    case iPad
    case iPhone
}

/// Where the External Display items live in the Viewer (FS-26 §5): a button
/// of their own on the iPad frame's toolbar; on a cover Viewer (iPhone, the
/// Duo, an iPad viewer outside the frame) a row of ⋯ with a submenu, right
/// under Slideshow (boards `PH_ExternalDisplay`, `DI_ExternalDisplay`).
/// Neither while no display shows ShotDex, nor in a private viewer (Hidden).
enum ExternalDisplayMenuPlacement: Equatable, Sendable {
    case none
    case toolbarButton
    case moreSubmenu

    static func resolve(isProjecting: Bool, isPrivate: Bool, isInFrame: Bool) -> Self {
        guard isProjecting, !isPrivate else { return .none }
        return isInFrame ? .toolbarButton : .moreSubmenu
    }
}
