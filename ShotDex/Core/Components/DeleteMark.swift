// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// A photo that will be deleted: the theme's scrim over it and a small
/// `theme.danger` disc with a bin in the top-trailing corner (Darkroom 18i,
/// D5). One look for Duplicates, Cull, Bursts and Compare's filmstrip, in
/// place of the red outlines and lowered opacities each drew its own way —
/// a third outline colour beside the accent ring and the white focus edge.
///
/// The scrim fills `shape` (a tile's rounded corners; a plain rectangle by
/// default), so the badge and its shadow stay unclipped. `showsBadge: false`
/// when the view already says "Trash" in its own words (the Duplicates
/// Keep/Trash pill).
private struct DeleteMark<ScrimShape: Shape>: ViewModifier {
    @Environment(\.theme) private var theme
    let isMarked: Bool
    let shape: ScrimShape
    let showsBadge: Bool
    let badgeSize: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay {
                if isMarked {
                    shape.fill(theme.scrim)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isMarked && showsBadge {
                    TrashBadge(size: badgeSize)
                        .padding(3)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// The bin disc of `DeleteMark`, on its own for a view that is not dimmed
/// (a large Compare pane, where the photo must stay readable to compare).
struct TrashBadge: View {
    @Environment(\.theme) private var theme
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: "trash.fill")
            .font(.system(size: max(9, size * 0.55), weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(theme.danger, in: Circle())
            .shadow(color: .black.opacity(0.35), radius: 2)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Dims the view and badges it with a bin when `isMarked` (see `DeleteMark`).
    func deleteMark(_ isMarked: Bool, radius: CGFloat = 0, showsBadge: Bool = true, badgeSize: CGFloat = 18) -> some View {
        modifier(DeleteMark(isMarked: isMarked, shape: RoundedRectangle.app(radius),
                            showsBadge: showsBadge, badgeSize: badgeSize))
    }
}
#endif
