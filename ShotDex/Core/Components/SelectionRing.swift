// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// The ring around the one current card, tile, swatch or frame — the chosen
/// one, the one the keyboard is on — and around the place a drag will land.
/// The theme's selection colour at the theme's selection width (Darkroom:
/// the accent, 2pt; D4), an overlay, so it never changes the layout: the
/// stroke runs just inside the shape's edge, or `outset` beyond it. A ring that stands clear of a swatch uses
/// `outset: AppTheme.Size.selectionRingGap` — every swatch, tile and thumb
/// alike (Darkroom 18i, D12). `outset` is the ring's OUTER edge: the 2pt
/// stroke sits inside it, so 3.5 leaves 1.5pt of panel showing.
///
/// One ring for every screen, browsing and tools alike — the editor and
/// Video Studio too (user, 2026-12-05: the ring is the named exception to
/// "accent only on Save"). Not for a grid's selection mode (its UIKit cell
/// draws the Photos-style badge and ring), the Video Studio timeline (its own
/// cyan, so "selected" never reads as "on"), dashed outlines, or chips — a
/// chip shows it is chosen with its fill.
private struct SelectionRing<RingShape: InsettableShape>: ViewModifier {
    @Environment(\.theme) private var theme
    let isOn: Bool
    let shape: RingShape
    let outset: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            if isOn {
                shape
                    .strokeBorder(theme.selection, lineWidth: theme.selectionWidth)
                    .padding(-outset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// A selection ring on a rectangle with `radius` corners (0 for a
    /// photo's square edge). `outset` draws it that far outside the view —
    /// a gap between a swatch and its ring — and keeps the corners
    /// concentric.
    func selectionRing(_ isOn: Bool = true, radius: CGFloat = 0, outset: CGFloat = 0) -> some View {
        modifier(SelectionRing(isOn: isOn,
                               shape: RoundedRectangle.app(radius > 0 ? radius + outset : 0),
                               outset: outset))
    }

    /// A selection ring on another shape: a circle swatch, a capsule.
    func selectionRing(_ isOn: Bool = true, in shape: some InsettableShape, outset: CGFloat = 0) -> some View {
        modifier(SelectionRing(isOn: isOn, shape: shape, outset: outset))
    }
}
#endif
