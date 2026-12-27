import ShotDexKit
import SwiftUI

/// A layer as a tile: its kind's glyph, a text layer's in its own colour,
/// dimmed while hidden.
struct EditorLayerThumbnail: View {
    @Environment(\.theme) private var theme
    let overlay: PhotoOverlay
    let side: CGFloat
    /// The glyph's colour; nil is the text's own, or white.
    var tint: Color?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
        let glyphColor: Color = tint ?? (overlay.kind == .text
            ? Color(red: overlay.fill.red, green: overlay.fill.green, blue: overlay.fill.blue)
            : .white)
        shape
            .fill(theme.tools.control)
            .frame(width: side, height: side)
            .overlay {
                Image(systemName: overlay.kind == .shape ? overlay.shapeStyle.systemImage : overlay.kind.systemImage)
                    .font(EditorTheme.font(.callout, weight: .medium))
                    .foregroundStyle(glyphColor)
            }
            .opacity(overlay.isVisible ? 1 : EditorTheme.rowDisabled)
    }
}
