import CoreGraphics

/// Fixed geometry of the collage editor (DESIGN.md tier D, Turn 5 §1). Measured
/// in points on a 393×852 Dynamic-Island iPhone; the panel is a pure function of
/// nothing (it never resizes) and the stage is whatever is left between the tray
/// and the panel. Radii/spacing themselves come from `AppTheme`; this file only
/// holds the collage-specific *lengths* the shared scale has no name for.
///
/// The command band over the Dynamic Island reuses the photo editor's band
/// tokens (`EditorLayoutMetrics.editorTopBand*`) so the two tools sit their
/// controls at the same height as the island.
enum CollageMetrics {
    // MARK: Panel

    /// Width of the side inspector that replaces the bottom panel on a
    /// regular-width screen. Same reasoning as the photo editor's sidebar,
    /// and inside its documented 280…420 range: wide enough for a slider row
    /// with its label and value, narrow enough to leave the canvas the stage.
    static let inspectorWidth: CGFloat = 320

    /// Total panel height — identical on Layout, Style and Text so switching tab
    /// never makes the panel jump.
    static let panelHeight: CGFloat = 216
    /// Tab-specific content zone above the bottom bar. 152 = 216 − 54 − 10.
    static let panelContentHeight: CGFloat = 152
    /// Bottom bar: the group tabs plus the Export pill.
    static let panelBottomBarHeight: CGFloat = 54
    /// One Layout / Style / Text tab. 56, not the Video Studio's 72: three
    /// tabs, Back and Export must fit the Duo cover's 382pt beside its rail.
    static let groupTabWidth: CGFloat = 56
    /// Bare home-indicator inset under the bottom bar.
    static let panelSafeAreaInset: CGFloat = 10

    // Layout tab's three tiers, summing to `panelContentHeight`.
    /// Counter row: `[ − ] N [ + ]` on the leading edge, `☆ Save preset` trailing.
    static let counterRowHeight: CGFloat = 44
    /// Aspect chip row (horizontal scroll).
    static let aspectRowHeight: CGFloat = 34
    /// Template strip (horizontal scroll).
    static let templateRowHeight: CGFloat = 74

    // MARK: Command band (leading Undo/Redo/Original, trailing status + ⋯)

    /// Circular command button on the band. The editor's band owns this
    /// number — two tools whose command rows look identical must not drift
    /// apart because one of them kept its own copy of 34.
    static var commandButtonSize: CGFloat { EditorLayoutMetrics.editorFloatingCommandButtonSize }

    static func commandButtonSize(isRegularWidth: Bool) -> CGFloat {
        EditorLayoutMetrics.editorFloatingCommandButtonSize(isRegularWidth: isRegularWidth)
    }
    /// Full command-band height (row + top inset) — used to position the lift
    /// drop banner just below it.
    static let commandBandHeight: CGFloat = 48

    // MARK: Unplaced tray

    /// Resting tray height; hidden entirely when there is nothing unplaced.
    static let trayHeight: CGFloat = 48
    /// Tray height while a photo is being held for set-aside (§7 guidance).
    static let trayExpandedHeight: CGFloat = 56
    /// One unplaced thumbnail.
    static let trayThumbnailSize: CGFloat = 36
    static let trayThumbnailSpacing: CGFloat = 6
    /// Beyond this many the tray scrolls horizontally rather than wrapping.
    static let trayScrollThreshold: Int = 8

    // MARK: Stage

    /// The collage frame never grows past this on its long screen axis.
    ///
    /// 353 is the phone's content width; on an iPad it is a postage stamp in
    /// the middle of a 1032pt stage, so a regular-width window lets the frame
    /// take whatever the stage leaves instead. The cap is not a design
    /// preference, it is the phone's width written down.
    static let maxFrameWidth: CGFloat = 353

    static func maxFrameWidth(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? .greatestFiniteMagnitude : maxFrameWidth
    }

    // MARK: Counter / bottom controls

    /// `[ − ] N [ + ]` container.
    static let counterHeight: CGFloat = 32
    /// Export (§12): the accent disc, the size of the editor's Save and
    /// Video Studio's Export (tierd-unify D2), touched at 44.
    static let exportDisc: CGFloat = 36

    /// Same rule as the command discs and the template tiles: a regular-width
    /// window grows the tool's own controls, because 32 and 38 are the
    /// phone's numbers and nothing on a 1032pt stage is competing for the
    /// points. At regular width both clear 44 outright, so no hit inset is
    /// needed there.
    static func counterHeight(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? 44 : counterHeight
    }

    static func exportDisc(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? AppTheme.Size.minTouch : exportDisc
    }

    /// What the compact counter's step buttons add to their hit shape to
    /// reach 44 from a 32pt row — DESIGN.md §308's rule for a tier-D control
    /// that keeps its drawn size.
    static let counterStepHitInset: CGFloat = -((AppTheme.Size.minTouch - counterHeight) / 2)

    // MARK: Aspect chips

    static let aspectChipHeight: CGFloat = 28
    /// Padding added to each side of the 28pt chip to make a 44pt target, then
    /// taken back off the layout. Video Studio's chip band already does this;
    /// the collage chips never got it.
    static let aspectChipHitInset: CGFloat = 8
    static let aspectChipMinWidth: CGFloat = 44

    // MARK: Template cells

    static let templateCellSize: CGFloat = 52

    static let inspectorTemplateCellSize: CGFloat = 66
    static let inspectorTemplateColumns = 4

    // MARK: The iPad frame (FS-21.02b §2, boards `IP_Collage`, `IPP21_Collage`)

    /// Four tiles fill the 360pt inspector's 328pt content: 4 × 76 + 3 × 8.
    static let frameTemplateCellSize: CGFloat = 76
    /// The Set Aside panel in the sidebar's place (landscape), inset 8.
    static let frameTrayPanelWidth: CGFloat = 188
    /// A set-aside photo in that panel, 3:2.
    static let frameTrayPanelThumbnail = CGSize(width: 156, height: 104)
    /// The dashed drop zone at the foot of that panel; grows with its text.
    static let frameTrayDropZoneHeight: CGFloat = 96
    /// The thinnest band beside the canvas still drawn as a drop target
    /// while a cell is lifted — a drop there sets it aside either way.
    static let frameDropBandMinimum: CGFloat = 12
    /// A photo in the portrait strip under the canvas.
    static let frameTrayStripThumbnail = CGSize(width: 120, height: 80)
}
