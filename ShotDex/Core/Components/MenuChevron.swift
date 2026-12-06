import SwiftUI

/// The up-down chevron after a value that opens a menu or a picker ("Size
/// 2048 px ⌃⌄"). `.list` on the browsing screens, in the secondary text
/// colour of the value it follows; `.tool` inside a tool panel (editor,
/// Video Studio, collage, watermark) in the tools palette. `compact` is the
/// smaller glyph for a value set in caption text.
///
/// The partner of `DisclosureChevron` (a row that pushes); built on the Mac
/// too, where there is no `Theme` and the system's secondary label stands in.
struct MenuChevron: View {
    enum Style { case list, tool }

    #if os(iOS)
    @Environment(\.theme) private var theme
    #endif
    var style: Style = .list
    var compact = false

    init(_ style: Style = .list, compact: Bool = false) {
        self.style = style
        self.compact = compact
    }

    var body: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(font)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }

    private var font: Font {
        switch style {
        case .list: compact ? .caption2.weight(.semibold) : .caption.weight(.semibold)
        // EditorTheme.font's sizes; that type is iOS-only and this is shared.
        case .tool: .system(size: compact ? 10 : 12, weight: .semibold)
        }
    }

    private var color: Color {
        #if os(iOS)
        style == .list ? theme.textSecondary : theme.tools.secondaryText
        #else
        Color(nsColor: .secondaryLabelColor)
        #endif
    }
}
