// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// A glyph centred on a filled disc: the one drawing behind every small
/// round control and round badge (D3). The caller names the colours — a
/// browsing screen passes theme roles, a tool panel its own — so one shape
/// serves every tier and the disc is not rebuilt by hand at each site.
/// Read-only by itself: wrap it in a `Button` for a control, or use
/// `CompactIconButton` on a browsing screen.
struct IconDisc: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let systemImage: String
    private let side: CGFloat
    private let font: Font
    private let glyph: Color
    private let fill: Color
    private let bounce: Int?

    /// - Parameters:
    ///   - side: the disc's diameter. Below 44 the caller owns the hit
    ///     target (`CompactIconButton` grows it; a tool band has its own).
    ///   - font: the glyph's font, sized to the disc.
    ///   - bounce: when it changes, the glyph bounces once (the viewer's
    ///     ±10 s, which a double-tap fires too); nothing under Reduce Motion.
    init(_ systemImage: String, side: CGFloat, font: Font, glyph: Color = .white, fill: Color, bounce: Int? = nil) {
        self.systemImage = systemImage
        self.side = side
        self.font = font
        self.glyph = glyph
        self.fill = fill
        self.bounce = bounce
    }

    var body: some View {
        glyphView
            .frame(width: side, height: side)
            .background(fill, in: Circle())
    }

    @ViewBuilder
    private var glyphView: some View {
        let image = Image(systemName: systemImage)
            .font(font)
            .foregroundStyle(glyph)
        if let bounce, !reduceMotion {
            image.symbolEffect(.bounce, options: .nonRepeating.speed(1.6), value: bounce)
        } else {
            image
        }
    }
}

/// The small round button on a browsing screen (tiers A–C): a section's
/// `+`, a card's close. Drawn `Size.compactButton` on the theme's quiet fill
/// and touched at `Size.minTouch` — the touch grows past the drawing without
/// taking layout room, so a section header stays its own height. The floating
/// 52pt glass button over a photo is `GlassIconButton`.
struct CompactIconButton: View {
    @Environment(\.theme) private var theme
    private let systemImage: String
    private let accessibilityLabel: Text
    private let action: () -> Void

    init(_ systemImage: String, accessibilityLabel: Text, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    var body: some View {
        let grow = (AppTheme.Size.minTouch - AppTheme.Size.compactButton) / 2
        Button(action: action) {
            IconDisc(systemImage, side: AppTheme.Size.compactButton,
                     font: .body.weight(.semibold), glyph: theme.textPrimary, fill: theme.fill)
                .padding(grow)
                .contentShape(Rectangle())
                .padding(-grow)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

extension View {
    /// A toolbar toggle that is on (Hide Inspector, External Display): the
    /// theme's quiet disc behind its glyph, not the accent — chrome says
    /// "pressed", the accent stays for the one action of the screen.
    func toolbarPressedDisc(_ isOn: Bool, side: CGFloat) -> some View {
        modifier(ToolbarPressedDisc(isOn: isOn, side: side))
    }
}

private struct ToolbarPressedDisc: ViewModifier {
    @Environment(\.theme) private var theme
    let isOn: Bool
    let side: CGFloat

    func body(content: Content) -> some View {
        content.background {
            if isOn {
                Circle().fill(theme.fill).frame(width: side, height: side)
            }
        }
    }
}
#endif
