import SwiftUI

#if os(iOS)

/// The round tick that says a row or a tile is chosen.
///
/// `.row` sits in a list row: an accent-filled check when chosen (the
/// current selection is one of accent's two jobs, DESIGN §3.1), a tertiary
/// ring when not. `.overlay` sits on a photo: a white check on an accent
/// disc when chosen, a white ring when not, both with a soft shadow so
/// they read on any picture.
///
/// Decorative: the row or tile that carries it states the selection to
/// VoiceOver (`.isSelected`, or a value), so the glyph is hidden.
struct SelectionCheck: View {
    enum Style { case row, overlay }

    @Environment(\.theme) private var theme
    let isSelected: Bool
    var style: Style = .row
    var font: Font

    init(_ isSelected: Bool, style: Style = .row, font: Font? = nil) {
        self.isSelected = isSelected
        self.style = style
        self.font = font ?? (style == .row ? .title3 : .system(size: 20, weight: .semibold))
    }

    var body: some View {
        let glyph = Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(font)
        Group {
            switch style {
            case .row:
                glyph.foregroundStyle(isSelected ? theme.accent : theme.textTertiary)
            case .overlay:
                glyph
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, theme.accent)
                    .shadow(radius: 1)
            }
        }
        .accessibilityHidden(true)
    }
}
#endif
