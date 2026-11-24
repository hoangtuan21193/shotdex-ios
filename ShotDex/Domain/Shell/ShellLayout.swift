import CoreGraphics

/// Which root an iPad window gets (FS-21.01b §1): the phone's tab bar, or the
/// Mac-style frame — sidebar · content · inspector under a toolbar — with the
/// sidebar laid over the content or pinned beside it.
///
/// Chosen by the **window's width** at three fixed marks, never by size class
/// or orientation: a size class calls a 1032pt portrait iPad and a 1376pt
/// landscape one the same thing, and the frame needs ~1100pt to hold a pinned
/// 320pt sidebar, a 360pt inspector and a grid worth having beside them.
///
/// Pure and platform-neutral so the tests (and the Mac, FS-21 K6) can call it
/// without UIKit: the caller passes the idiom it read.
enum ShellLayout: String, Equatable, Sendable {
    /// The phone's layout: tab bar Library · Collections · Utilities + Search,
    /// navigation bars, inspectors as sheets. Every iPhone (the Duo's 951pt
    /// inner screen included) and an iPad window under 700pt.
    case phone
    /// 700–1099pt: the frame, sidebar hidden until Show Sidebar lays it over
    /// the content; the inspector is a bottom sheet with Done.
    case overlaySidebar
    /// 1100pt and wider: the frame, sidebar pinned beside the content and the
    /// inspector a 360pt column.
    case pinnedSidebar

    /// The device family, read by the caller. The Duo is a phone: its inner
    /// screen is wider than 700pt but its layout stays the phone's (FS-21 §2,
    /// plan risk R1), which is why the width alone cannot decide.
    enum Idiom: Sendable {
        case phone
        case pad
    }

    /// Below this a window gets the phone layout.
    static let frameMinimumWidth: CGFloat = 700
    /// From this the sidebar is pinned and the inspector is a column.
    static let pinnedMinimumWidth: CGFloat = 1100
    /// Board `Main`: the floating sidebar's width.
    static let sidebarWidth: CGFloat = 320
    /// Board `IP_LibrarySelect`: the inspector column's width.
    static let inspectorWidth: CGFloat = 360

    static func resolve(windowWidth: CGFloat, idiom: Idiom) -> ShellLayout {
        guard idiom == .pad, windowWidth >= frameMinimumWidth else { return .phone }
        return windowWidth >= pinnedMinimumWidth ? .pinnedSidebar : .overlaySidebar
    }

    /// The Mac-style frame rather than the tab bar.
    var usesFrame: Bool { self != .phone }

    /// The sidebar shows when the window opens; otherwise Show Sidebar lays
    /// it over the content.
    var showsSidebarAtFirst: Bool { self == .pinnedSidebar }

    /// The inspector is a column beside the content; otherwise a sheet.
    var inspectorIsColumn: Bool { self == .pinnedSidebar }

    /// A tier-D tool (Resize, Compress Videos, Collage and its export,
    /// Combine Photos) keeps its inspector a 360pt column on the right and
    /// its main action on the toolbar (FS-21 K8, `ToolInspectorLayout`) —
    /// in portrait too, where the Library's inspector is a sheet: the tool
    /// is a cover with no sidebar, so 1032pt has room (FS-21.02b §2, AC-58).
    /// The phone layout — every iPhone, the Duo — keeps its own.
    var toolInspectorIsColumn: Bool { usesFrame }
}
