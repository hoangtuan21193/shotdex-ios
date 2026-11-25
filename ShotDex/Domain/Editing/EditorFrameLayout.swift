import CoreGraphics
import Foundation

/// The photo editor in the iPad frame (FS-21.02 §4–§5, boards `IP1_Edit`,
/// `IPP1_Edit`; replaces FS-03.17a): one toolbar row across the window —
/// Show Sidebar · Back · file name over its source line · Adjust/Crop/Mask/
/// Heal/Markup · [Undo · Redo] [History · Reset All · Revert · Recall] ·
/// Fit · Hide Inspector · Compare · Save — a fixed 360pt inspector on the
/// right and a 320pt Presets/History sidebar on the left. No rail, no drag
/// to resize, no left/right choice and no `⋯` (user 2026-11-23: same as the
/// iPhone). The Duo keeps FS-03.17b; the phone FS-03.13.
enum EditorFrameLayout {
    /// The inspector column: the shell's own width.
    static let inspectorWidth: CGFloat = 360
    /// Presets — My Looks · Presets · LUTs — and History.
    static let sidebarWidth: CGFloat = 320
    /// Toolbar controls draw 44 — the toolbar's touch size on iPad.
    static let control: CGFloat = 44
    static let toolSegmentWidth: CGFloat = 76
    static let toolSegmentHeight: CGFloat = 40
    /// The capsule's inset around its segments: 5 × 76 + 6 = 386 (board).
    static let toolPickerInset: CGFloat = 3
    /// 16 from each window edge, 12 between groups (FS-03.17 §3).
    static let edgeInset: CGFloat = 16
    static let groupGap: CGFloat = 12
    /// The file name never goes below this before the tools take a row of
    /// their own.
    static let titleMinWidth: CGFloat = 136
    /// …and never more than this beside the tools on one row.
    static let titleMaxWidth: CGFloat = 360
    static let separatorHeight: CGFloat = 22
    /// The histogram's clipping toggles: drawn 36, touched 44 (board).
    static let clippingButton: CGFloat = 36
    /// The photo keeps at least this much width between the columns; below
    /// it the Presets/History sidebar floats over the photo instead.
    static let minimumPhotoWidth: CGFloat = 400
    /// The accent Save pill as it draws "Save" (board 78; "Export" on a
    /// server run is ~95 and takes it from the title).
    static let saveWidth: CGFloat = 78

    /// How many tools the picker holds (`tools`, in the app target).
    static let toolCount = 5

    /// The iPad in its frame: an iPad window wide enough for the wide editor,
    /// not the Duo's inner display.
    static func applies(isPad: Bool, isDuoInner: Bool, isWideEditor: Bool) -> Bool {
        isPad && !isDuoInner && isWideEditor
    }

    static var toolPickerWidth: CGFloat {
        CGFloat(toolCount) * toolSegmentWidth + toolPickerInset * 2
    }

    /// A separator inside a toolbar capsule: 1pt rule, 4pt either side.
    static let separatorWidth: CGFloat = 9
    /// Each capsule's own inset around its buttons.
    static let capsuleInset: CGFloat = 2

    /// [Undo · Redo | History · Reset All · Revert · Recall | Fit · Hide
    /// Inspector | Compare] · Save — nine 44pt buttons and three rules in
    /// one capsule, then the pill.
    static var trailingWidth: CGFloat {
        capsuleInset * 2 + control * 9 + separatorWidth * 3 + groupGap + saveWidth
    }

    /// [Show Sidebar | Back].
    static var leadingWidth: CGFloat { capsuleInset * 2 + control * 2 + separatorWidth }

    /// Whether the tools fit on the toolbar row beside a readable file name
    /// (landscape 1376: yes; portrait 1032: the tools take a second row,
    /// as `IPP1_Edit` draws them).
    static func toolsFitOnToolbarRow(width: CGFloat) -> Bool {
        let needed = edgeInset * 2 + leadingWidth + groupGap + titleMinWidth + groupGap
            + toolPickerWidth + groupGap + trailingWidth
        return width >= needed
    }

    /// Whether the sidebar has to float over the photo: side by side it
    /// would leave the photo less than `minimumPhotoWidth` (Split View,
    /// Stage Manager, a portrait window with the inspector up).
    static func sidebarOverlaysPhoto(windowWidth: CGFloat, showsInspector: Bool) -> Bool {
        windowWidth - sidebarWidth - (showsInspector ? inspectorWidth : 0) < minimumPhotoWidth
    }

    /// "Photos Library · Fujifilm X-T5 · 3 of 48": where the photo lives,
    /// the camera, and its place in a multi-photo run. Parts it does not
    /// know are left out.
    static func subtitle(source: String?, camera: String?, index: Int?, count: Int) -> String {
        var parts: [String] = []
        if let source, !source.isEmpty { parts.append(source) }
        if let camera, !camera.isEmpty { parts.append(camera) }
        if let index, count > 1 {
            parts.append(String(localized: "\(index + 1) of \(count)", comment: "iPad editor toolbar subtitle: this photo's place in the run being edited, e.g. 3 of 48"))
        }
        return parts.joined(separator: " · ")
    }
}
