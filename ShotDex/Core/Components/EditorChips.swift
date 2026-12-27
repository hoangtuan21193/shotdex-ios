import SwiftUI

// iOS only: tier-D panel chips.
#if os(iOS)
import UIKit

/// The editor's one chip. Inside the photo editor (`editorUsesPanelStyle`,
/// FS-03.12 §4) it is 30pt, white text, white 20% when selected and 6% otherwise —
/// no accent, no border. Everywhere else (Collage, the other tools)
/// it keeps the 28pt accent chip those screens were built with.
struct EditorChipButtonStyle: ButtonStyle {
    let isSelected: Bool
    /// Equal-width chips in a strip give the title the room instead: at 88pt a
    /// four-chip strip cannot also spend 16pt on padding ("Highlights" clipped).
    var horizontalPadding = EditorStripLayout.chipHorizontalPadding

    func makeBody(configuration: Configuration) -> some View {
        EditorChipBody(configuration: configuration, isSelected: isSelected, horizontalPadding: horizontalPadding)
    }
}

private struct EditorChipBody: View {
    @Environment(\.theme) private var theme
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    let horizontalPadding: CGFloat
    @Environment(\.editorUsesPanelStyle) private var usesPanelStyle

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
        if usesPanelStyle {
            configuration.label
                .font(isSelected ? EditorTheme.chipLabelSelected : EditorTheme.chipLabel)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(EditorLayoutMetrics.editorPanelRowMinimumScale)
                .padding(.horizontal, horizontalPadding)
                .frame(height: EditorStripLayout.chipHeight)
                .background(isSelected ? theme.tools.chipSelected : theme.tools.chipIdle, in: shape)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .minimumHitTarget(drawnHeight: EditorStripLayout.chipHeight)
        } else {
            // Selected: accent in the older tier-D tools.
            configuration.label
                .font(EditorTheme.font(.footnote, weight: .medium))
                .foregroundStyle(isSelected ? .white : theme.tools.secondaryText)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(height: 28)
                .background(
                    isSelected
                        ? theme.accent
                        : theme.tools.control.opacity(configuration.isPressed ? 0.6 : 1),
                    in: shape
                )
                .minimumHitTarget(drawnHeight: 28)
        }
    }
}

#endif
