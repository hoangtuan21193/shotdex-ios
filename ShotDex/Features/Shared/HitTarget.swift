import SwiftUI

extension View {
    /// Grows a control's **hit shape** to Apple's 44pt minimum without
    /// changing what is drawn.
    ///
    /// `DESIGN.md` §"Chrome tầng D": a 28–32pt tier-D chip or pill keeps its
    /// look and gets a 44pt target by padding, reshaping and un-padding
    /// (DUO_LOOP 22b — one rule for the editor, the Video Studio and the
    /// collage, not a Duo special case). Vertical only: a width that
    /// overlaps its neighbour's shape trades one missed tap for another, so
    /// narrow controls set their width themselves; a disc with room all round
    /// uses `minimumHitTarget(drawnSide:)`.
    func minimumHitTarget(drawnHeight: CGFloat) -> some View {
        let grow = max(0, (AppTheme.Size.minTouch - drawnHeight) / 2)
        return padding(.vertical, grow)
            .contentShape(Rectangle())
            .padding(.vertical, -grow)
    }

    /// Both axes, for a disc with free room on every side — the Duo cover's
    /// Save, drawn 36 in a 56pt column (FS-03.17c §2). Unlike the vertical
    /// helper this one does **not** un-pad: the layout frame really is 44×44,
    /// because a `Menu` (the file-copy Save) hit-tests by its layout frame and
    /// would ignore a grown content shape. The caller takes the growth out of
    /// its own spacing so nothing moves.
    func minimumHitTarget(drawnSide: CGFloat) -> some View {
        padding(max(0, (AppTheme.Size.minTouch - drawnSide) / 2))
            .contentShape(Rectangle())
    }

    /// A band disc's touch shape: its circle, or — on the Duo cover's band,
    /// whose top 19pt take no touches — a layout frame grown into the
    /// rectangle below the dead band (FS-03.17c §2, row 19b2). The frame
    /// itself grows, not just the content shape, because the Undo `Menu`
    /// hit-tests by its label's layout frame.
    @ViewBuilder
    func bandHitShape(_ coverItem: DuoCoverBandItem?) -> some View {
        if let coverItem {
            padding(EditorLayoutMetrics.duoCoverBandHitPadding(coverItem))
                .contentShape(Rectangle())
        } else {
            contentShape(Circle())
        }
    }
}
