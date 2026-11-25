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
    static let separatorHeight: CGFloat = 22
    /// The histogram's clipping toggles: drawn 36, touched 44 (board).
    static let clippingButton: CGFloat = 36
    /// The photo keeps at least this much width between the columns; below
    /// it the Presets/History sidebar floats over the photo instead.
    static let minimumPhotoWidth: CGFloat = 400
    /// The accent Save pill as it draws "Save" (board 78; "Export" on a
    /// server run is ~95 and takes it from the title).
    static let saveWidth: CGFloat = 78

    /// The histogram card's EXIF line under the graph (board 112 = 92 + 20).
    static let exifStripHeight: CGFloat = 20
    /// The inspector's drawn controls — the Look picker, the Amount field,
    /// a stage tool's Reset / Cancel / Apply — draw 36 inside a 44 touch.
    static let inspectorControlHeight: CGFloat = 36
    static let lookAmountWidth: CGFloat = 56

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

    /// The status bar's band, kept clear even though the editor hides the
    /// status bar: the toolbar sits at y 32 as every `IP*` board draws it,
    /// and its corner capsules stay off the display's ~36pt corner curve.
    static let toolbarTop: CGFloat = 24

    /// The file name's column on a one-row toolbar, its 12pt lead included:
    /// 279 puts the tools at x 408 at 1376 (board `IP1_Edit`); a narrower
    /// window gives it what is left after the tools and commands.
    static let titleColumnMaxWidth: CGFloat = 279

    static func titleColumnWidth(width: CGFloat) -> CGFloat {
        let fixed = edgeInset * 2 + leadingWidth + groupGap + toolPickerWidth + groupGap + trailingWidth
        return min(titleColumnMaxWidth, max(0, width - fixed))
    }

    /// Whether the file name keeps at least `titleMinWidth` on the first row
    /// once the tools have gone to the second. A Split View or Stage Manager
    /// window near the wide editor's 700pt floor leaves it ~28pt beside the
    /// commands: there it moves down to the second row, before the tools.
    static func titleFitsOnToolbarRow(width: CGFloat) -> Bool {
        width - (edgeInset * 2 + leadingWidth + groupGap + groupGap + trailingWidth) >= titleMinWidth
    }

    /// Whether the tools' row is wide enough to centre them over the photo
    /// alone (beside the inspector); narrower, they take the window's width.
    static func toolsFitOverPhoto(width: CGFloat, showsInspector: Bool) -> Bool {
        width - (showsInspector ? inspectorWidth : 0) - edgeInset * 2 >= toolPickerWidth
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

    /// "ISO 400", "56 mm", "f/1.4", "1/250 s" — what the row knows, in
    /// that order (board `IP1_Edit`'s histogram foot). Empty without a row.
    static func exifStrip(_ metadata: PhotoMetadata?) -> [String] {
        guard let metadata else { return [] }
        var cells: [String] = []
        if let iso = metadata.iso, iso > 0 { cells.append("ISO \(iso)") }
        if let focal = metadata.focalLength, focal > 0 {
            cells.append(focal.formatted(.number.precision(.fractionLength(0...1))) + " mm")
        }
        if let aperture = metadata.aperture, aperture > 0 {
            cells.append("f/" + aperture.formatted(.number.precision(.fractionLength(0...1))))
        }
        if let shutter = metadata.shutterSpeedSeconds, shutter > 0 {
            cells.append(SelectionSummaryText.shutterText(shutter) + " s")
        }
        return cells
    }

    /// The Look Amount field's text as 0–100, or nil when it is not a number.
    static func lookAmount(typed text: String) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")
        guard let value = Int(digits) else { return nil }
        return min(100, max(0, value))
    }

    /// "DSCF4127.RAF · Photos Library · 9 adjustments" under Save Edit's
    /// title on the iPad (board `IP12_Save`). No count while nothing changed.
    static func saveSubtitle(fileName: String?, source: String?, adjustmentCount: Int) -> String {
        var parts = [fileName, source].compactMap { $0 }.filter { !$0.isEmpty }
        if adjustmentCount > 0 {
            parts.append(String(localized: "\(adjustmentCount) adjustments", comment: "iPad Save Edit sheet subtitle: how many things the edit changes, e.g. 9 adjustments"))
        }
        return parts.joined(separator: " · ")
    }
}
