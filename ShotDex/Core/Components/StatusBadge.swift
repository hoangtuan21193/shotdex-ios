// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// A one- or two-word state set beside a name: Offline, Not Syncing, Added,
/// a source's kind. Secondary text on the theme's quiet fill, in a capsule —
/// a word, not a control, so it never takes the accent and never looks
/// tappable. One style for every browsing screen (D3); it reads the theme, so
/// tiers A–C only — a tool panel draws its own. The vertical inset is half a
/// step so the capsule stays on the caption's line instead of standing
/// taller than the row's text.
///
/// Not for a count of unread things (a notification badge is filled with
/// the accent), a label set straight on a photo (`PhotoOverlayPill`), or a
/// chip the user taps to add or remove something.
struct StatusBadge: View {
    @Environment(\.theme) private var theme
    private let title: Text
    private let systemImage: String?

    init(_ title: Text, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }

    init(_ title: String, systemImage: String? = nil) {
        self.init(Text(verbatim: title), systemImage: systemImage)
    }

    var body: some View {
        Group {
            if let systemImage {
                Label { title } icon: { Image(systemName: systemImage) }
            } else {
                title
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(theme.textSecondary)
        .lineLimit(1)
        .padding(.horizontal, AppTheme.Spacing.sm)
        .padding(.vertical, AppTheme.Spacing.xs / 2)
        .background(theme.fill, in: Capsule())
        .fixedSize()
    }
}
#endif
