import SwiftUI

/// The chevron at the end of a row that opens something. `.list` on the
/// browsing screens; `.tool` inside a tool panel (editor, Video Studio),
/// where it is drawn smaller and dimmer on black.
///
/// Built on the Mac too (shared rows such as `SmartAlbumRuleRow` use it),
/// where there is no `Theme` and the system's tertiary label stands in.
struct DisclosureChevron: View {
    enum Style { case list, tool }

    #if os(iOS)
    @Environment(\.theme) private var theme
    #endif
    var style: Style = .list

    init(_ style: Style = .list) {
        self.style = style
    }

    var body: some View {
        Image(systemName: "chevron.forward")
            .font(style == .list ? .footnote.weight(.semibold) : .system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }

    private var color: Color {
        #if os(iOS)
        style == .list ? theme.textTertiary : theme.tools.dimText
        #else
        Color(nsColor: .tertiaryLabelColor)
        #endif
    }
}
