import CoreGraphics
import Foundation
import ShotDexKit
import SwiftUI

/// Corner the floating histogram card snaps to when the user lets go.
enum EditorHistogramCorner: String, CaseIterable, Codable, Sendable {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing

    var isTop: Bool { self == .topLeading || self == .topTrailing }
    var isLeading: Bool { self == .topLeading || self == .bottomLeading }
}

/// The kinds of control on the Duo cover's band, by drawn shape: the 34pt
/// discs (Back, Undo, Redo, History, Reset All, Revert, Recall), Compare
/// (a disc whose touch area stops at the tool column) and the 46×28
/// histogram over the column (FS-03.17c §2).
enum DuoCoverBandItem: CaseIterable, Sendable {
    case disc
    case compare
    case histogram

    var drawnSize: CGSize {
        switch self {
        case .disc, .compare:
            CGSize(width: EditorLayoutMetrics.editorFloatingCommandButtonSize,
                   height: EditorLayoutMetrics.editorFloatingCommandButtonSize)
        case .histogram:
            EditorLayoutMetrics.duoBandHistogramSize
        }
    }
}

/// Fixed geometry of the editor. The panel never resizes — not while scrolling,
/// changing tab, entering a mask, or dragging a slider. Only full-bleed takes it
/// away, so its height is a pure function of the screen.
enum EditorLayoutMetrics {
    // MARK: Turn 31 panel

    /// The "Turn 31" editor: a floating command row rides the Dynamic Island band
    /// over the photo (undo / redo / hold-for-original on the leading edge, the
    /// histogram mini and the ⋯ menu on the trailing edge), and one opaque panel is
    /// glued to the bottom. The panel never resizes. Its tiers, top to bottom, are
    /// the scrolling parameter zone (an optional target strip is its first row, not
    /// a tier of its own, so the panel is the same height on every tab), the group
    /// strip — a snap wheel flanked by Back and Save — and a bare home-indicator
    /// inset. There is no in-panel command row: everything that used to sit there
    /// moved onto the band or into the ⋯ menu. (FS-03.12)
    static let editorPanelHeight: CGFloat = 264
    /// The parameter zone: the scrolling rows. Fixed, so the panel stays 264 on
    /// every tab. It opens with an 8pt inset, then — when the group picks a
    /// target — a 40pt strip, then the rows. Every row is 40pt, so row *n* of every
    /// group lands on the same y whether or not a strip is showing.
    /// 185 = 264 − 54 group strip − 25 safe-area inset.
    static let editorParamZoneHeight: CGFloat = 185
    static let editorParamZoneTopInset: CGFloat = 8

    // MARK: Panel height by photo (FS-03.13a §2)

    /// The phone panel's three heights: 344 when the photo's letterbox can
    /// pay for the extra 80pt, 264 otherwise, 315 while Curve's graph is open
    /// on a 264 panel.
    static let phonePanelTall: CGFloat = 344
    static let phonePanelShort: CGFloat = 264
    static let phonePanelCurve: CGFloat = 315

    /// The Duo cover (FS-03.13d §3): a compact window with iOS's rail in a
    /// trailing safe area this wide or wider gets the tool column.
    static let duoCoverRailMinimum: CGFloat = 60
    static let duoCoverBandHeight: CGFloat = 44
    /// The histogram on a Duo band, cover and inner upright (DC/DIP boards):
    /// 46×28, a fixed size because the band's discs leave it no slack to flex.
    static let duoBandHistogramSize = CGSize(width: 46, height: 28)
    /// The narrowest compact band that carries FS-03.17's History · Reset All ·
    /// Revert · Recall discs as well as histogram · Compare · Save: the Duo's
    /// inner display held upright (669). A 402 phone has 118pt right of its
    /// island and has none of them (row 18d dropped its Undo hold menu).
    static let editorBandEditStateDiscsMinWidth: CGFloat = 600
    static let duoCoverListHeight: CGFloat = 300
    static let duoCoverListRadius = editorPanelCornerRadius

    static func usesDuoCoverColumn(isWide: Bool, windowTrailingInset: CGFloat) -> Bool {
        !isWide && windowTrailingInset >= duoCoverRailMinimum
    }

    // MARK: Duo cover band touch areas (FS-03.17c §2, row 19b2)

    /// The cover's top 19pt take no touches (measured on the simulator), so
    /// the band draws its 34pt discs at y9 like the DC boards and grows each
    /// touch area **downward**: 44 tall from y19, its last 19pt over the top
    /// of the photo (user 2026-11-24, option (a)).
    static let duoCoverDeadBandHeight: CGFloat = 19
    static let duoCoverBandDiscTop: CGFloat = 9
    /// The drawn gap between neighbours; each touch area takes half of it on
    /// either side, so the areas tile the band with no gap and no overlap.
    static let duoCoverBandGap: CGFloat = 5
    /// What is left of 382 once the nine controls and their gaps are laid
    /// out from 16 to 378 (board: Recall ends 284, Compare starts 293).
    static let duoCoverBandSlack: CGFloat = 4
    /// The band's own insets, less the half gap each end area carries:
    /// Back drawn at 16, the histogram ending at 378 (4 short of 382).
    static let duoCoverBandLeadingInset: CGFloat = AppTheme.Spacing.lg - duoCoverBandGap / 2
    static let duoCoverBandTrailingInset: CGFloat = AppTheme.Spacing.xs - duoCoverBandGap / 2
    /// The tool column's first cell (band 44 + 8 inset) and its leading edge
    /// (column x326 + 2): no band touch area may reach into a cell.
    static let duoCoverColumnCellsTop: CGFloat = duoCoverBandHeight + AppTheme.Spacing.sm
    static let duoCoverColumnCellsMinX: CGFloat = 328

    /// How far each band touch area reaches past its drawing — the padding
    /// that turns the drawn control into its touch area. `top` is negative:
    /// the area starts *below* the drawing's top, at the dead band's edge.
    /// Compare stops at the column's cell edge (x328) and the histogram,
    /// which sits wholly over the column, stops at its first cell (y52) —
    /// 33pt tall, the one band area under 44 (FS-03.17c §2).
    static func duoCoverBandHitPadding(_ item: DuoCoverBandItem) -> EdgeInsets {
        let drawn = item.drawnSize
        let drawnTop = duoCoverBandDiscTop + (editorFloatingCommandButtonSize - drawn.height) / 2
        let hitTop = duoCoverDeadBandHeight
        let hitBottom = item == .histogram ? duoCoverColumnCellsTop : hitTop + AppTheme.Size.minTouch
        let half = duoCoverBandGap / 2
        // Compare is drawn 293–327 and the histogram from 332 (board): their
        // 5pt gap splits 1 | 4, so the boundary falls on the cells' edge x328.
        let compareTrailing: CGFloat = 1
        // The 4pt the board leaves between Recall (ends 284) and Compare
        // (293) beyond the 5pt gap: Compare's area takes it, so no tap in
        // the band falls between two areas onto the photo.
        let compareLeading = half + duoCoverBandSlack
        let leading: CGFloat
        let trailing: CGFloat
        switch item {
        case .disc:
            (leading, trailing) = (half, half)
        case .compare:
            (leading, trailing) = (compareLeading, compareTrailing)
        case .histogram:
            (leading, trailing) = (duoCoverBandGap - compareTrailing, half)
        }
        return EdgeInsets(
            top: drawnTop - hitTop,
            leading: leading,
            bottom: hitBottom - (drawnTop + drawn.height),
            trailing: trailing
        )
    }

    /// The touch area's size: the drawing grown by its padding.
    static func duoCoverBandHitSize(_ item: DuoCoverBandItem) -> CGSize {
        let drawn = item.drawnSize
        let padding = duoCoverBandHitPadding(item)
        return CGSize(
            width: drawn.width + padding.leading + padding.trailing,
            height: drawn.height + padding.top + padding.bottom
        )
    }

    /// 344 when the photo, fitted to the stage width, still fits the height a
    /// 344 panel leaves — the 80pt come out of black bars, never out of the
    /// picture — else 264. `aspect` is width ÷ height after the saved crop;
    /// `filmstrip` is 56 in a multi-photo session, else 0.
    static func phonePanelHeight(
        screenHeight: CGFloat,
        topBand: CGFloat,
        filmstrip: CGFloat,
        stageWidth: CGFloat,
        aspect: Double
    ) -> CGFloat {
        guard aspect > 0 else { return phonePanelShort }
        let photoHeight = stageWidth / CGFloat(aspect)
        return photoHeight <= screenHeight - topBand - filmstrip - phonePanelTall ? phonePanelTall : phonePanelShort
    }

    /// Curve's graph needs 236pt of zone: a 264 panel grows to 315 while it
    /// is open; 344 already has room.
    static func phonePanelHeight(base: CGFloat, showsCurve: Bool) -> CGFloat {
        showsCurve && base == phonePanelShort ? phonePanelCurve : base
    }

    /// A multi-photo edit: the filmstrip's height is counted in `base`, and
    /// while a tool hides the strip the panel takes it back, so the photo
    /// does not move (FS-03.13d §2).
    static func phonePanelHeight(base: CGFloat, showsCurve: Bool, hiddenFilmstrip: CGFloat) -> CGFloat {
        phonePanelHeight(base: base, showsCurve: showsCurve) + hiddenFilmstrip
    }

    /// The parameter zone of a panel: the panel less the 54pt tool bar and
    /// the 25pt home inset — 265, 185 or 236.
    static func paramZoneHeight(panel: CGFloat) -> CGFloat {
        panel - editorGroupStripHeight - editorPanelSafeAreaInset
    }

    /// The photo's shape as the panel sees it: the asset's pixel size and the
    /// saved crop — known before any pixel loads, so an iCloud-only photo
    /// gets its panel at once (AC-6).
    static func panelAspect(pixelWidth: Int, pixelHeight: Int, crop: PhotoCropRecipe) -> Double? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        let width = Double(pixelWidth) * crop.rect.width
        let height = Double(pixelHeight) * crop.rect.height
        guard width > 0, height > 0 else { return nil }
        return crop.quarterTurns % 2 == 0 ? width / height : height / width
    }
    /// One row of the phone panel's grid: slider, switch, colour, font, hint, and the
    /// target strip. The fixed height is a tier-D exemption from sizing rows to the
    /// text (NF-06) — the grid is the point — so labels shrink instead (0.85 floor).
    static let editorPanelRowHeight: CGFloat = 40
    static let editorPanelRowLabelWidth: CGFloat = 78
    static let editorPanelRowValueWidth: CGFloat = 44
    static let editorPanelRowMinimumScale: CGFloat = 0.85
    /// The rows scroll under a fade to the panel colour, so the last visible row
    /// reads as "there is more" rather than as clipped.
    static let editorParamZoneFadeHeight: CGFloat = 22
    /// Top corners of the panel slab (`r-xl`); the photo sits above them.
    static let editorPanelCornerRadius: CGFloat = AppTheme.Radius.xl
    /// The slider's cursor: a slim white bar like Video Studio's, not a round
    /// knob (editor-look D1). The whole row is still the drag target.
    static let editorSliderCursorWidth: CGFloat = 4
    static let editorSliderCursorHeight: CGFloat = 18
    /// A panel row of glyph-over-label action cells (Crop's Rotate · Flip ·
    /// Straighten · Auto · Reset), as tall as a tool bar cell.
    static let editorActionRowHeight: CGFloat = 54
    /// The white dot before the name of a slider row whose value has left
    /// its rest point (tierd-unify D4).
    static let editedRowDot: CGFloat = 5
    /// The group-strip tier: `[Back 38] [wheel] [Save 42]`. Taller than the old chip
    /// row (54, not 40) because the wheel's chips are an icon over a label.
    static let editorGroupStripHeight: CGFloat = 54
    /// Target strip — "which area does this act on" — the first row *inside* the
    /// parameter zone (not a tier of its own): exactly one grid row.
    static let editorTargetStripHeight: CGFloat = editorPanelRowHeight
    /// The name beside the Mask / Markup thumbnail strip never gets less than
    /// this: with six or more thumbnails the strip scrolls rather than squeezing
    /// the name to one letter ("Rectangle" is ~68pt at 13pt semibold).
    static let editorThumbnailStripNameMinWidth: CGFloat = 72
    /// The sidebar's own Grade strip keeps its size — the sidebar layout is not
    /// part of the phone-panel rebuild.
    static let sidebarTargetStripHeight: CGFloat = 36
    /// Bare home-indicator zone under the group strip. 25pt, not the full 34: the
    /// wheel above it takes only horizontal swipes, which the system's bottom-edge
    /// (vertical) gesture does not claim.
    static let editorPanelSafeAreaInset: CGFloat = 25
    /// The band over the Dynamic Island. It carries the floating command row; the
    /// photo starts at its bottom edge so it never touches the island. This 48 is a
    /// *floor*: the band is grown to the device's top safe-area inset (≈59 on Face-ID
    /// iPhones) when that is larger, so a tall aspect-fit photo begins below the
    /// island's bottom rather than being sliced by it.
    static let editorTopBandHeight: CGFloat = 48

    /// The band's floor for a window's width class. Regular width carries 44pt discs
    /// (`editorFloatingCommandButtonSize(isRegularWidth:)`), and 11 + 44 overruns the
    /// 48pt phone band — on a regular-width window too narrow for the sidebar (the
    /// iPhone Duo's inner display held upright, 669pt, no top inset) the row's bottom
    /// half was cut off by the photo. Regular width gets the disc plus the same 11pt
    /// above and below it.
    static func editorTopBandHeight(isRegularWidth: Bool) -> CGFloat {
        guard isRegularWidth else { return editorTopBandHeight }
        return editorFloatingCommandRowTopInset * 2 + editorFloatingCommandButtonSize(isRegularWidth: true)
    }

    // MARK: Wide-screen sidebar

    /// Window width from which the editor lays out like Lightroom on a desktop:
    /// the tools become a vertical sidebar beside the photo instead of a slab
    /// under it. Measured against the window, not the size class, so an iPad in
    /// a narrow Split View keeps the phone layout and a phone in landscape does
    /// not — below this the sidebar would leave the photo a letterbox.
    static let sidebarMinCanvasWidth: CGFloat = 700
    /// And tall enough that the sidebar's fixed chrome is not the whole panel.
    static let sidebarMinCanvasHeight: CGFloat = 600
    /// Portrait used to fail a third test — wider than it is tall — and fall back
    /// to the phone's slab. That test is gone (2026-09-22): rotating an iPad must
    /// not change the editor's vocabulary, and it did. Landscape showed five
    /// collapsible sections, portrait showed a fourteen-chip wheel, on the same
    /// device, and a person had to learn both.
    ///
    /// The price is real and was measured before the swap, with a 3:2 landscape
    /// frame: 11" portrait 834×1194 leaves the canvas 466 wide, so the photo is
    /// 311 of 1194pt — **27%** — against 62% under the old bottom slab; 13"
    /// portrait is 34% against 64%. Landscape is unaffected (11" 1210×834 keeps
    /// the photo at 71% of the canvas). The way out of a small photo is the rail:
    /// tapping the open mode's icon folds the panel away and gives the width back.
    static func usesSidebar(width: CGFloat, height: CGFloat) -> Bool {
        width >= sidebarMinCanvasWidth && height >= sidebarMinCanvasHeight
    }
    /// Sidebar width the user can drag between, and where it starts. 280 still
    /// fits a slider row with its value; past 420 the photo starts paying for
    /// space the rows cannot use.
    static let sidebarWidthRange: ClosedRange<CGFloat> = 280...420
    static let sidebarDefaultWidth: CGFloat = 320
    /// The drag strip on the sidebar's inner edge. 10pt: a 44pt target would eat
    /// into the rows, and this edge is dragged, not tapped.
    static let sidebarResizeHandleWidth: CGFloat = 10
    /// What the same strip answers to. Drawn thin, grabbed wide.
    static let sidebarResizeGrabWidth: CGFloat = 24
    /// The sidebar's own title row, holding the collapse control.
    static let sidebarHeaderHeight: CGFloat = 44
    /// One collapsible section header in the sidebar.
    static let sidebarSectionHeaderHeight: CGFloat = 44
    /// The always-on histogram at the top of the sidebar.
    static let sidebarHistogramHeight: CGFloat = 92
    /// What it shrinks to on a short column: the graph band alone, without the
    /// padding and the labels around it. The histogram **never leaves the panel**
    /// — a graph read continuously while a slider moves cannot cost a tap per
    /// glance — so the short column pays for it by making it smaller, not by
    /// handing it back to the command band.
    static let sidebarShortColumnHistogramHeight: CGFloat = 56
    /// The Duo's inner display, the shortest column the editor gets (669pt
    /// behind an 80pt band): the graph band alone, smaller again, and no mode
    /// title under it — the rail already says which mode is open (DUO_LOOP
    /// 20b). Together ~52pt back for the parameter cards.
    static let sidebarDuoInnerHistogramHeight: CGFloat = 40

    /// The histogram block for a column of this height.
    static func sidebarHistogramHeight(forColumnHeight height: CGFloat, isDuoInner: Bool = false) -> CGFloat {
        if isDuoInner { return sidebarDuoInnerHistogramHeight }
        return isShortColumn(height) ? sidebarShortColumnHistogramHeight : sidebarHistogramHeight
    }

    /// Gap between two section cards, and the padding inside one. 8 everywhere
    /// except a short column, where 6 buys back ~20pt across five cards — the
    /// difference between the Light card fitting the Duo's scroll area and not.
    static func sidebarCardSpacing(forColumnHeight height: CGFloat) -> CGFloat {
        isShortColumn(height) ? 6 : 8
    }

    /// The commit bar at the foot of the three stage modes — Crop & Geometry,
    /// Mask, Markup — carrying `[↺] [Cancel] [Apply]`. Edit and Presets have no
    /// foot at all. 48 = a 32pt control with 8pt above and below.
    static let sidebarCommitBarHeight: CGFloat = 48
    /// A primary action in the editor's chrome — `Save` in the command band,
    /// `Apply` in the commit bar. Distinguished by **colour**, not by size: an
    /// accent pill this tall and only as wide as its word, against the 240×50
    /// slab it replaces, which was the largest block of colour on a screen whose
    /// job is judging colour.
    static let editorPrimaryButtonHeight: CGFloat = 32
    static let editorPrimaryButtonMaxWidth: CGFloat = 96

    /// How tall a slider row's touch target is, whatever the row itself measures.
    /// The knob is 18pt (FS-03.12), still well short of what a pencil or a pointer
    /// needs, so the target around it is a full 44.
    static let sidebarSliderHitHeight: CGFloat = 44

    /// True for a column that can no longer hold a parameter group whole.
    static func isShortColumn(_ height: CGFloat) -> Bool {
        height < sidebarShortColumnHeight
    }

    /// Below this window height the sidebar drops the two rows it can do
    /// without, because the column can no longer hold a parameter group.
    ///
    /// The iPhone Duo's inner display is the case: 951×669 passes both wide-layout
    /// gates and then leaves the panel `669 − 52 bar − 24 + 24 safe areas` = 593pt,
    /// of which the fixed furniture — histogram 112, mode header 40, Look row 52,
    /// dividers, footer 74 — is 293, **49%**. Light alone is 44 + 8 × 46 = 412pt
    /// against the 300 that leaves: the default group does not fit, and neither do
    /// eight collapsed headers. Folding the Look row and the histogram block
    /// returns 165pt and the same column holds Light with room over. 800, not 700:
    /// an iPad in a half-height Split View is in the same trouble.
    static let sidebarShortColumnHeight: CGFloat = 800

    /// The vertical tool rail on the window's outer edge — Lightroom's own
    /// arrangement, and the reason the sidebar no longer carries a horizontal
    /// four-up tool strip: the modes are mutually exclusive, they are always
    /// reachable (the rail stays when the panel is collapsed), and a column of
    /// icons costs 48pt of width rather than 44pt of the panel's height, which
    /// is the dimension the parameter list is short of.
    static let sidebarRailWidth: CGFloat = 48
    /// The panel's own mode header — the group's name and the Auto button.
    static let sidebarModeHeaderHeight: CGFloat = 40
    /// The Look row under it: a two-line label and Browse. **Being removed**
    /// (2026-09-22): the film look has one way in, the rail's Presets stop, and
    /// the row cost 52pt of every screenful to say the same thing twice.
    static let sidebarLookRowHeight: CGFloat = 52
    /// One stacked slider row in the sidebar: name and value on the first line,
    /// the track full width underneath. 46, against the phone's 34, because the
    /// track is the thing being bought — a 320pt panel gives it ~288pt of travel
    /// instead of the 170pt left over beside an inline label and value.
    static let sidebarSliderRowHeight: CGFloat = 46
    /// One colour-mix band swatch in the sidebar's channel picker.
    static let sidebarSwatchDiameter: CGFloat = 22
    /// The filmstrip under a wide canvas. Shorter than the phone's 96/124: the
    /// sidebar already spends the width, so the strip should not also spend a
    /// tenth of the height, and at this size a frame is still judgeable.
    static let wideFilmstripThumbnailSide: CGFloat = 56
    static let wideFilmstripHeight: CGFloat = 72

    // MARK: Reference view

    /// Which way to cut the canvas in two when a reference frame is pinned.
    ///
    /// Not a fixed side-by-side: what matters is how big each photo ends up,
    /// and that depends on both the shape of the canvas and the shape of the
    /// photo. A landscape frame in a portrait canvas is far bigger stacked —
    /// splitting that canvas vertically halves the one dimension the photo
    /// already has plenty of. A portrait frame in a landscape canvas is the
    /// other way round. Both panes are the same size, so measuring one is
    /// enough.
    ///
    /// `.horizontal` means the panes sit side by side, `.vertical` means one
    /// above the other.
    static func referenceSplit(canvas: CGSize, aspectRatio: CGFloat) -> Axis {
        guard canvas.width > 0, canvas.height > 0, aspectRatio > 0 else { return .horizontal }
        let sideBySide = fittedArea(
            aspectRatio: aspectRatio,
            in: CGSize(width: canvas.width / 2, height: canvas.height)
        )
        let stacked = fittedArea(
            aspectRatio: aspectRatio,
            in: CGSize(width: canvas.width, height: canvas.height / 2)
        )
        // Ties go to side by side: two frames at the same height are easier to
        // compare than two at the same width, because the eye travels along a
        // line rather than across one.
        return stacked > sideBySide ? .vertical : .horizontal
    }

    /// How much of a pane a photo of this shape actually covers.
    static func fittedArea(aspectRatio: CGFloat, in pane: CGSize) -> CGFloat {
        guard pane.width > 0, pane.height > 0, aspectRatio > 0 else { return 0 }
        let paneAspect = pane.width / pane.height
        let size = aspectRatio > paneAspect
            ? CGSize(width: pane.width, height: pane.width / aspectRatio)
            : CGSize(width: pane.height * aspectRatio, height: pane.height)
        return size.width * size.height
    }

    // MARK: Multi-photo filmstrip

    /// The strip of the open selection under the canvas. Thumbnail plus the
    /// padding above and below it.
    /// Big enough to judge a frame from, which is the whole point of having the
    /// run on screen: at 64pt a thumbnail said "this is a photo" and nothing
    /// else, and picking between two frames of the same subject meant switching
    /// the canvas back and forth.
    /// The phone filmstrip's frame corner: `r-track`, the Video Studio
    /// timeline's radius, which DESIGN.md §5 extends to it (FS-03.13d §2).
    static let filmstripCellRadius: CGFloat = 6
    static let filmstripThumbnailSide: CGFloat = 96
    static let filmstripHeight: CGFloat = 124
    /// The floating command row inside the band: 34pt circular buttons, 37 tall,
    /// inset 11 from the band's top so the row sits level with the Dynamic Island.
    static let editorFloatingCommandRowHeight: CGFloat = 37
    static let editorFloatingCommandRowTopInset: CGFloat = 11
    static let editorFloatingCommandButtonSize: CGFloat = 34

    /// 34pt is what fits beside the Dynamic Island on a 393pt phone, where the
    /// band is the scarce thing. On a 1032pt iPad there is no island and no
    /// scarcity, and 34pt discs read as specks with a hand's width of empty
    /// band between them — so regular width gets the 44pt the rest of the
    /// system uses.
    static func editorFloatingCommandButtonSize(isRegularWidth: Bool) -> CGFloat {
        isRegularWidth ? 44 : editorFloatingCommandButtonSize
    }
    /// Horizontal inset for the command clusters from each screen edge. Must clear
    /// the device's rounded corner (≈55–62pt radius on Face-ID iPhones) at the row's
    /// vertical band so a 34pt disc is never sliced by the corner; the clusters can
    /// still sit right up against the Dynamic Island in the middle. Same value on
    /// both edges so undo (left-most) and ⋯ (right-most) are equally safe.
    static let editorFloatingCommandSideInset: CGFloat = 20
    /// On-screen width of the Dynamic Island, plus a hair of margin, used to keep
    /// the stretchable histogram pill out from under it. Face-ID iPhones are ~126pt;
    /// a touch wider so the pill's edge parks just clear of the cutout.
    static let editorDynamicIslandWidth: CGFloat = 132

    /// Where the stretchable histogram pill should start (its leading x), given the
    /// band's full width: just right of the Dynamic Island. The pill then runs from
    /// here out to the ⋯ button, filling the band's right half.
    static func editorHistogramPillLeading(bandWidth: CGFloat) -> CGFloat {
        bandWidth / 2 + editorDynamicIslandWidth / 2
    }

    /// The gap inside one band group (FS-03.17 §3: 5 inside a group, 12
    /// between groups).
    static let editorBandGroupSpacing: CGFloat = 5

    /// The clear reserve between Redo and the pill on an island phone's band:
    /// what puts the pill's leading edge on `editorHistogramPillLeading`,
    /// less the two HStack gaps either side of it. `leftClusterWidth` is Back
    /// through Redo.
    static func editorPhoneBandReserve(bandWidth: CGFloat, leftClusterWidth: CGFloat) -> CGFloat {
        max(
            0,
            editorHistogramPillLeading(bandWidth: bandWidth)
                - editorFloatingCommandSideInset - leftClusterWidth - editorBandGroupSpacing * 2
        )
    }

    /// The histogram pill's width on an island phone's band (PH01, FS-03.18
    /// §6): Back · Undo · Redo | island | histogram · Compare · Save, the right
    /// three one group 5pt apart. The pill starts at
    /// `editorHistogramPillLeading` and runs to Compare — 37pt on a 402pt
    /// iPhone 17. Compare | Save at 12, as the wide bands have it, left 20pt
    /// (row 18b): too little to read or hit. FS-03.13a's 40×28 is the most
    /// that fits beside the island once Compare rides the band.
    static func editorPhoneBandHistogramWidth(bandWidth: CGFloat) -> CGFloat {
        let trailing = editorFloatingCommandButtonSize * 2 + editorBandGroupSpacing * 2
        return bandWidth - editorFloatingCommandSideInset - trailing - editorHistogramPillLeading(bandWidth: bandWidth)
    }

    // MARK: Group wheel

    /// One wheel chip: an icon over a label. Fixed width so the snap picker has a
    /// regular stride and the chip nearest the centre is unambiguous.
    static let editorGroupChipWidth: CGFloat = 58
    static let editorGroupChipHeight: CGFloat = 42
    /// The fade over each end of the wheel, dissolving chips into the panel
    /// colour. **A whole chip wide, not 26.** Between Back (38) and Save (42)
    /// with padding and gaps the wheel gets about 286pt on a 402pt phone, which
    /// is 4.3 chips of 58 + 8 stride — so an edge chip is always part-visible.
    /// At 26 the cut landed on the letters and the neighbour read as broken
    /// text ("ight", "Point Co") rather than as "there is more here".
    static let editorGroupWheelEdgeFade: CGFloat = editorGroupChipWidth

    // MARK: Legacy panel constants (Collage / Video Studio, draw takeover)

    /// Still used by the Collage and Video Studio panels, the other tier-D tools and
    /// the drawing top bar — the photo editor's own panel uses the 40pt grid above.
    static let editorPanelFixedHeight: CGFloat = 240
    static let editorActionBarHeight: CGFloat = 40
    static let editorGroupNavHeight: CGFloat = 48
    /// One parameter row. Every gesture surface (label, track, value) spans the
    /// full row width at this height, so a value can be dragged from anywhere on it.
    static let editorRowHeight: CGFloat = 34
    static let editorRowLabelWidth: CGFloat = 88
    static let editorRowValueWidth: CGFloat = 40
    /// Mini histogram, in the Dynamic Island band. Tapping it expands the floating
    /// card over the photo.
    static let editorMiniHistogramSize = CGSize(width: 56, height: 29)

    /// Height the parameter-row list gets: the whole parameter zone, less its top
    /// inset and the target strip when one is shown. The panel height is unaffected.
    static func editorParamAreaHeight(hasTargetStrip: Bool) -> CGFloat {
        editorParamZoneHeight - editorParamZoneTopInset
            - (hasTargetStrip ? editorTargetStripHeight : 0)
    }

    // MARK: Curve graph

    static let curvePointDiameter: CGFloat = 13
    /// A touch this close to a control point grabs it; farther is empty graph.
    static let curvePointHitRadius: CGFloat = 26

    // MARK: Floating histogram card

    /// The expanded histogram card that floats over the photo. Tapping the mini
    /// histogram opens it; it drags to any corner and taps closed.
    static let histogramCardWidth: CGFloat = 152
    static let histogramCardHeight: CGFloat = 86
    static let histogramCollapsedHeight: CGFloat = 30
    /// Margin the card keeps from the image edges when parked in a corner.
    static let histogramInset: CGFloat = 12

    static func histogramSize(collapsed: Bool) -> CGSize {
        collapsed
            ? CGSize(width: editorMiniHistogramSize.width, height: histogramCollapsedHeight)
            : CGSize(width: histogramCardWidth, height: histogramCardHeight)
    }

    /// Resting centre of the card for a given corner inside the image bounds.
    static func histogramCenter(
        for corner: EditorHistogramCorner,
        cardSize: CGSize,
        in bounds: CGRect
    ) -> CGPoint {
        let field = bounds.insetBy(dx: histogramInset, dy: histogramInset)
        let x = corner.isLeading
            ? field.minX + cardSize.width / 2
            : field.maxX - cardSize.width / 2
        let y = corner.isTop
            ? field.minY + cardSize.height / 2
            : field.maxY - cardSize.height / 2
        return CGPoint(x: x, y: y)
    }

    /// Corner nearest a dropped centre, so the card snaps to whichever quadrant
    /// the user let go in.
    static func nearestHistogramCorner(
        to center: CGPoint,
        in bounds: CGRect
    ) -> EditorHistogramCorner {
        let isLeading = center.x <= bounds.midX
        let isTop = center.y <= bounds.midY
        if isTop { return isLeading ? .topLeading : .topTrailing }
        return isLeading ? .bottomLeading : .bottomTrailing
    }
    /// Fine-adjust: press in place this long, then drag, and the value moves at
    /// `sliderFineGain` of the normal rate.
    static let sliderFineHoldSeconds: Double = 0.3
    static let sliderFineGain: Double = 0.25

    /// Top padding for the editor's first row so `Cancel` / `Done` sit level with
    /// the Dynamic Island instead of below it, giving the photo the safe-area
    /// height back. The status bar is hidden in the editor, so nothing collides.
    static let dynamicIslandRowTopInset: CGFloat = 10
    /// Gap left under the tab bar. The editor takes the bottom safe area for
    /// itself so the photo is taller; this keeps the tab labels clear of the home
    /// indicator without giving the full 34pt back.
    static let panelBottomInset: CGFloat = 16
    /// Breathing room around the photo while the Crop tool is up, so the frame's
    /// handles sit inside the screen rather than on its edge.
    static let cropStageInset: CGFloat = 30
    static let maskNavigationRowHeight: CGFloat = 44
    static let sliderRowHeight: CGFloat = 32
    /// Total height of one slider/toggle row in the edit panel. 36pt on purpose —
    /// under the 44pt HIG tap minimum — so the panel fits more sliders per
    /// screenful. The track's pan area still spans the full row.
    static let sliderRowTotalHeight: CGFloat = 36
    static let sliderLabelWidth: CGFloat = 78
    static let sliderValueWidth: CGFloat = 44
    /// The pan has to travel this far before either the scroll view or a slider
    /// is declared the owner of the gesture. Deliberately below
    /// `UIPanGestureRecognizer`'s own ~10pt threshold: the slider must reject a
    /// vertical pan *before* the recognizer would otherwise begin and lock the
    /// scroll view out.
    static let gestureArbitrationDistance: CGFloat = 8
    /// And this far before a claimed slider actually writes a value, so a tap or
    /// a flick across the panel never nudges an adjustment.
    static let sliderActivationDistance: CGFloat = 6
    /// What a **pencil or a pointer** has to travel instead. Those two do not
    /// drift: a finger resting on a track wanders a few points on its own, which
    /// is what the 6 is guarding against, while a pencil tip that moves 2pt
    /// moved because the hand meant it to. Holding both to the finger's number
    /// is why a small deliberate nudge felt like the control had missed.
    static let sliderPreciseActivationDistance: CGFloat = 2

    /// The activation threshold for the input doing the dragging.
    static func sliderActivationDistance(isPrecise: Bool) -> CGFloat {
        isPrecise ? sliderPreciseActivationDistance : sliderActivationDistance
    }
    /// How far off the horizontal a pan may be and still belong to a slider.
    /// Comparing |dy| against |dx| was far too generous — a 40° diagonal flick
    /// counted as horizontal — so a list of sliders was hard to scroll.
    static let sliderAngleTolerance: CGFloat = 25
    /// Distance in points either side of a slider's identity value where the knob
    /// snaps onto it, so returning a slider to 0 does not need pixel precision.
    /// Small on purpose: a wide detent makes small values near 0 unreachable.
    static let sliderDetentDistance: CGFloat = 6

    /// True when a pan is within `sliderAngleTolerance` of the horizontal axis.
    static func isHorizontalPan(dx: CGFloat, dy: CGFloat) -> Bool {
        guard dx != 0 || dy != 0 else { return false }
        guard dx != 0 else { return false }
        return abs(dy) <= abs(dx) * tan(sliderAngleTolerance * .pi / 180)
    }

    /// Snaps `value` onto `detent` while the finger is within
    /// `sliderDetentDistance` of it. `width` is the track's on-screen width, so
    /// the pull is a constant distance in points at any range.
    static func snapped(
        _ value: Double,
        detent: Double,
        range: ClosedRange<Double>,
        trackWidth: CGFloat
    ) -> Double {
        guard trackWidth > 0 else { return value }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return value }
        let tolerance = span * Double(sliderDetentDistance / trackWidth)
        return abs(value - detent) <= tolerance ? detent : value
    }


    // MARK: Mask guides

    /// Same knob as the crop frame: the two tools should feel like one hand.
    static let maskGuideKnobSize: CGFloat = 18
    static let maskGuideHitTarget: CGFloat = 44
    /// Smallest radius a radial gradient can be squeezed to — matches
    /// `PhotoEditorController.setGradient`.
    static let minimumMaskRadius = 0.02

    /// Normalized mask coordinate to a point inside the fitted image rect.
    static func maskViewPoint(_ point: NormalizedPoint, in rect: CGRect) -> CGPoint {
        CGPoint(
            x: rect.minX + rect.width * CGFloat(point.x),
            y: rect.minY + rect.height * CGFloat(point.y)
        )
    }

    /// View point back to a normalized mask coordinate, clamped to the image.
    /// Unlike the paint layer's mapping this never returns nil: a knob drag that
    /// wanders off the photo should pin to the edge, not stop responding.
    static func maskNormalizedPoint(_ point: CGPoint, in rect: CGRect) -> NormalizedPoint {
        guard rect.width > 0, rect.height > 0 else { return .center }
        return NormalizedPoint(
            x: min(1, max(0, (point.x - rect.minX) / rect.width)),
            y: min(1, max(0, (point.y - rect.minY) / rect.height))
        )
    }

    static func clampedMaskRadius(_ value: Double) -> Double {
        min(1, max(minimumMaskRadius, value))
    }

    /// Bounding box of a radial gradient's ellipse in view coordinates.
    /// `radiusX` is a fraction of the image width and `radiusY` of its height —
    /// the renderer scales each axis independently, so the guide must too.
    /// `feather` > 0 shrinks the box to the solid core the renderer keeps:
    /// the ramp runs from `(1 − feather) · radius` out to the full radius.
    static func radialGuideRect(
        center: NormalizedPoint,
        radiusX: Double,
        radiusY: Double,
        feather: Double = 0,
        in rect: CGRect
    ) -> CGRect {
        let scale = CGFloat(max(0, 1 - feather))
        let rx = rect.width * CGFloat(radiusX) * scale
        let ry = rect.height * CGFloat(radiusY) * scale
        let mid = maskViewPoint(center, in: rect)
        return CGRect(x: mid.x - rx, y: mid.y - ry, width: rx * 2, height: ry * 2)
    }

    /// Feather implied by a finger sitting at `location`: 0 on the ellipse's own
    /// edge, 1 at its centre. `radii` are the ellipse's half-extents in view
    /// points, so the reading follows the ellipse's shape rather than a circle.
    static func maskFeather(
        at location: CGPoint,
        center: CGPoint,
        radii: CGSize
    ) -> Double {
        guard radii.width > 0, radii.height > 0 else { return 0 }
        let ratio = hypot(
            (location.x - center.x) / radii.width,
            (location.y - center.y) / radii.height
        )
        return min(1, max(0, 1 - Double(ratio)))
    }

    /// Brush footprint the renderer will stamp: a fraction of the image's short
    /// edge, mirroring `PhotoRenderService.brushMask`.
    static func brushDiameter(size: Double, in rect: CGRect) -> CGFloat {
        CGFloat(size) * min(rect.width, rect.height)
    }

    /// How much of that footprint stays fully opaque before the feather ramp.
    ///
    /// The number itself lives in `BrushStrokeRasterizer`, which is in
    /// ShotDexKit: the renderer is what has to agree with it, and two copies of
    /// a curve like this drift. This is the editor's way of asking.
    static func brushCoreScale(feather: Double) -> CGFloat {
        BrushStrokeRasterizer.coreScale(feather: feather)
    }

    /// Diameter to draw the brush cursor at *inside the zoomed stack*, so that on
    /// screen it always comes back out as `brushDiameter` — the footprint the
    /// stroke will record, whatever the photo is pinched to. This is the whole
    /// point of a screen-sized brush: zooming in is how small detail is reached.
    ///
    /// The 8pt floor is a *screen* floor for the same reason — it is applied
    /// before the divide, so the multiply back out leaves exactly 8pt.
    static func brushCursorDiameter(
        size: Double,
        in rect: CGRect,
        zoomScale: CGFloat
    ) -> CGFloat {
        max(8, brushDiameter(size: size, in: rect)) / max(1, zoomScale)
    }

    /// Matches the Size slider in the mask popup.
    static let brushSizeRange = 0.02...0.5

    /// How a brush control reads out: a bare 0–100 number, the way Lightroom writes
    /// Size, Feather and Flow.
    ///
    /// Not a percentage, because the thing it is a percentage *of* differs per
    /// control and none of them is the photo: Size is a fraction of the short edge,
    /// Feather a fraction of the stamp, Flow a fraction of full opacity. A `%` sign
    /// invites the reading "50% of the picture", which Size at 0.25 is not. The
    /// number is simply where the knob sits on its own slider — so the top of every
    /// brush control is 100 and they can be compared at a glance.
    static func brushAmountText(_ value: Double, in range: ClosedRange<Double>) -> String {
        guard range.upperBound > 0 else { return "0" }
        let position = min(1, max(0, value / range.upperBound))
        return "\(Int((position * 100).rounded()))"
    }

    // MARK: Zoom

    /// How far the photo can be pinched open in the editor. 10×, one stop past
    /// Lightroom's own 8× ceiling: painting a mask into small detail — an eyelash,
    /// a power line — is what the zoom is for, and the brush is a screen size, so
    /// every extra stop is a finer brush rather than just a bigger picture.
    ///
    /// The picture itself stops sharpening before here: the settle render caps at
    /// `zoomedSettleEdge` (4800px), which on a phone is roughly 400%. Past that the
    /// photo is being magnified rather than resolved — still the right trade, since
    /// what is being aimed at is the *mask*, not the grain.
    static let maximumZoomScale: CGFloat = 10

    /// What a stroke records when it is painted at `zoomScale`.
    ///
    /// The Size slider is a *screen* size: the ring under the finger stays the
    /// same size however far the photo is zoomed, so zooming in is how the user
    /// paints finer detail. The recipe stores image-relative sizes, so the number
    /// that gets written has to shrink by exactly the zoom.
    static func paintedSize(_ size: Double, zoomScale: CGFloat) -> Double {
        size / Double(max(1, zoomScale))
    }

    /// Offset that keeps the pixel under the pinch's own anchor point still while
    /// the scale changes from `startScale` to `scale`.
    ///
    /// Without it the photo scales about the middle of the stage, so pinching open
    /// on a corner walks that corner off screen and finding the detail again costs
    /// a two-finger pan — which is most of the work when the reason for zooming was
    /// to paint one small thing.
    ///
    /// `anchor` and `startOffset` are in stage points; the maths is the inverse of
    /// the stage's own `scaleEffect(scale).offset(offset)`, which scales about the
    /// stage's centre.
    static func anchoredZoomOffset(
        anchor: CGPoint,
        stage: CGSize,
        startScale: CGFloat,
        startOffset: CGSize,
        scale: CGFloat
    ) -> CGSize {
        guard startScale > 0 else { return startOffset }
        let ratio = scale / startScale
        let dx = anchor.x - stage.width / 2
        let dy = anchor.y - stage.height / 2
        return CGSize(
            width: dx - (dx - startOffset.width) * ratio,
            height: dy - (dy - startOffset.height) * ratio
        )
    }

    /// Zoom readout, rounded the way a percentage is read: 100, 250, 800.
    static func zoomPercent(_ scale: CGFloat) -> Int {
        Int((scale * 100).rounded())
    }

    /// How much of the stage may be left empty on one side by panning. Half:
    /// dragging a zoomed photo until only a sliver of it is left on screen is a
    /// dead end — there is nothing under the finger to drag it back with.
    static let maximumPannedAwayFraction: CGFloat = 0.5

    /// Furthest the zoomed photo may be pushed along one axis before at least
    /// `1 − maximumPannedAwayFraction` of the stage would stop being covered.
    ///
    /// `content` is the photo's on-screen length once zoomed, `viewport` the
    /// stage's. A photo shorter than the viewport (a panorama's height, or any
    /// photo at 1×) can still slide until its edge reaches the stage edge and no
    /// further — it never leaves, so nothing is gained by pinning it.
    static func panLimit(content: CGFloat, viewport: CGFloat) -> CGFloat {
        guard viewport > 0 else { return 0 }
        let slack = abs(viewport - content) / 2
        let coverage = min(content, viewport)
        return slack + max(0, coverage - viewport * maximumPannedAwayFraction)
    }

    /// Pulls a pan offset back inside `panLimit` on both axes. Applied to every
    /// pan *and* to every zoom change, because pinching back out shrinks the
    /// content and can leave a previously legal offset out of bounds.
    static func clampedZoomOffset(
        _ offset: CGSize,
        imageSize: CGSize,
        zoomScale: CGFloat,
        stage: CGSize
    ) -> CGSize {
        let limitX = panLimit(content: imageSize.width * zoomScale, viewport: stage.width)
        let limitY = panLimit(content: imageSize.height * zoomScale, viewport: stage.height)
        return CGSize(
            width: min(limitX, max(-limitX, offset.width)),
            height: min(limitY, max(-limitY, offset.height))
        )
    }

    /// Endpoints of a line through `point`, perpendicular to `axis`, `length`
    /// long. This is the Lightroom-style guide for a linear gradient: the two
    /// rails through its start and end points. A degenerate axis (both points on
    /// top of each other) falls back to a vertical axis so the rails stay
    /// horizontal rather than vanishing.
    static func perpendicularSegment(
        through point: CGPoint,
        axis: CGVector,
        length: CGFloat
    ) -> (CGPoint, CGPoint) {
        let magnitude = hypot(axis.dx, axis.dy)
        let unit: CGVector = magnitude > 0
            ? CGVector(dx: axis.dx / magnitude, dy: axis.dy / magnitude)
            : CGVector(dx: 0, dy: 1)
        let half = length / 2
        // Perpendicular of (dx, dy) is (−dy, dx).
        return (
            CGPoint(x: point.x - unit.dy * half, y: point.y + unit.dx * half),
            CGPoint(x: point.x + unit.dy * half, y: point.y - unit.dx * half)
        )
    }

    /// Aspect-fit rect of an image inside a container, used by the stage for
    /// overlay placement and for mapping taps back to normalized coordinates.
    static func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        fittedRect(aspectRatio: imageSize.width / imageSize.height, in: container)
    }

    /// The same fit expressed as a ratio, which is what the editor stage uses.
    ///
    /// Laying out from the preview bitmap's pixel size meant the photo — and every
    /// guide over it — shifted a fraction of a point whenever the same recipe was
    /// re-rendered at a different resolution. Invisible at 1×; at 800% the same
    /// fraction is eight times as wide and reads as the picture jumping.
    static func fittedRect(aspectRatio: CGFloat, in container: CGSize) -> CGRect {
        guard aspectRatio > 0, aspectRatio.isFinite,
              container.width > 0, container.height > 0
        else { return CGRect(origin: .zero, size: container) }
        let scale = min(1, container.height * aspectRatio / container.width)
        let size = CGSize(
            width: container.width * scale,
            height: container.width * scale / aspectRatio
        )
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }
}
