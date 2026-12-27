import CoreGraphics

/// The kind of window a screen is laid out for, chosen by the **window** — its
/// size and the inset the system keeps on its trailing edge — never by the
/// device's name, so an iPad in Slide Over is a phone and a Stage Manager
/// window that is wide but short is the Duo's inner display.
///
/// One classifier for every such decision; no screen writes its own test.
enum WindowLayoutClass: CaseIterable, Equatable, Sendable {
    /// Compact, no trailing rail: an iPhone, or any narrow window.
    case phone
    /// Compact with an 84pt trailing rail: the Duo's cover display.
    case duoCover
    /// Wide but short: the Duo's inner display.
    case duoInner
    /// Wide, not short, wider than tall (an iPad on its side).
    case iPadLandscape
    /// Wide, not short, at least as tall as wide (an iPad upright).
    case iPadPortrait

    /// Narrower than this is compact.
    static let wideWindowWidth: CGFloat = 600
    /// A compact window with at least this much on its trailing edge is the
    /// Duo's cover: the system keeps that strip for its rail.
    static let coverRailInset: CGFloat = 84
    /// Shorter than this is a short window (NF-05 §4).
    static let shortWindowHeight: CGFloat = 720

    static func resolve(window: CGSize, trailingInset: CGFloat) -> WindowLayoutClass {
        guard window.width >= wideWindowWidth else {
            return trailingInset >= coverRailInset ? .duoCover : .phone
        }
        if isShortWindow(height: window.height) { return .duoInner }
        return window.width > window.height ? .iPadLandscape : .iPadPortrait
    }

    /// The class of a window whose trailing inset may not be known yet.
    ///
    /// A compact window cannot be told apart from the Duo's cover until the
    /// system has reported its trailing inset — and drawing the phone layout
    /// first would flash a phone frame on the cover before it jumps to the
    /// rail. So a compact window with no inset yet has no class: the screen
    /// draws nothing until it does. A wide window does not wait; its inset
    /// changes nothing.
    static func resolve(window: CGSize, knownTrailingInset: CGFloat?) -> WindowLayoutClass? {
        if let knownTrailingInset { return resolve(window: window, trailingInset: knownTrailingInset) }
        return window.width >= wideWindowWidth ? resolve(window: window, trailingInset: 0) : nil
    }

    /// The window, from a reader inside the safe area: the reader's own size
    /// plus the four insets around it. The thresholds are written against the
    /// window, not the safe area.
    static func windowSize(
        content: CGSize,
        top: CGFloat,
        bottom: CGFloat,
        leading: CGFloat,
        trailing: CGFloat
    ) -> CGSize {
        CGSize(width: content.width + leading + trailing, height: content.height + top + bottom)
    }

    /// The window is short (NF-05 §4): a layout budgeted for a tall phone or
    /// a deep iPad does not fit, whatever the width.
    static func isShortWindow(height: CGFloat) -> Bool {
        height < shortWindowHeight
    }

    var isCompact: Bool { self == .phone || self == .duoCover }
}
