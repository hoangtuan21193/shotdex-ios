import Foundation

/// When the Mac Library window hides its sidebar for want of room, and when
/// it gives it back (FS-18.01 §4, AC-2, AC-3): below **1100pt** wide — below
/// **1280pt** while the inspector is open — the sidebar goes; widened past
/// the line it comes back, unless the user hid it by hand.
///
/// It acts only when the width *crosses* the line, never on every resize
/// step: a sidebar the user shows again in a narrow window stays until the
/// window crosses the line once more.
struct MacSidebarAutoHide: Equatable, Sendable {
    static let threshold: Double = 1100
    static let thresholdWithInspector: Double = 1280

    static func threshold(inspectorOpen: Bool) -> Double {
        inspectorOpen ? thresholdWithInspector : threshold
    }

    enum Change: Equatable, Sendable {
        case hide
        case show
    }

    /// The sidebar is hidden because the window got narrow: widening gives it back.
    private(set) var isHiddenByWidth = false
    /// The user hid it (toolbar button, View › Hide Sidebar): no width brings it back.
    private(set) var isHiddenByUser = false
    /// Whether the window was narrow at the last look; nil before the first
    /// look and after a page (viewer, editor…) had the window.
    private(set) var wasNarrow: Bool?
    /// The user showed the sidebar while the window was narrow: it stays,
    /// through pages too, until the width crosses the line again.
    private(set) var isShownByUserWhileNarrow = false

    /// The window's width or its inspector changed. Returns what to do to
    /// the sidebar, or nil to leave it.
    mutating func layoutChanged(width: Double, inspectorOpen: Bool, sidebarShown: Bool) -> Change? {
        let isNarrow = width < Self.threshold(inspectorOpen: inspectorOpen)
        defer { wasNarrow = isNarrow }
        guard isNarrow != wasNarrow else { return nil }
        isShownByUserWhileNarrow = false
        if isNarrow {
            guard sidebarShown else { return nil }
            isHiddenByWidth = true
            return .hide
        }
        defer { isHiddenByWidth = false }
        guard !sidebarShown, isHiddenByWidth, !isHiddenByUser else { return nil }
        return .show
    }

    /// The sidebar was shown or hidden by anything but `layoutChanged` — the
    /// user's toolbar button, the menu, a page handing the window back.
    mutating func sidebarChanged(shown: Bool) {
        if shown {
            if wasNarrow == true, isHiddenByWidth || isHiddenByUser { isShownByUserWhileNarrow = true }
            isHiddenByWidth = false
            isHiddenByUser = false
        } else if !isHiddenByWidth {
            isHiddenByUser = true
        }
    }

    /// A page gives a shown sidebar back to a window too narrow for it.
    /// Returns true when it should come back hidden (no slide in and straight
    /// out), hidden for width — widening brings it back; false when the user
    /// had shown it in the narrow window.
    mutating func pageGaveBackNarrow() -> Bool {
        wasNarrow = true
        guard !isShownByUserWhileNarrow else { return false }
        isHiddenByWidth = true
        return true
    }

    /// A page (viewer, editor, a tool) took the window and hid the sidebar
    /// itself: when it gives the window back the width is looked at afresh.
    mutating func pageTookWindow() {
        wasNarrow = nil
    }
}
