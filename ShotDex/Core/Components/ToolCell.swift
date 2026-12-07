import SwiftUI

// iOS only: the tier-D bars it serves are, and `EditorTheme` (its type ramp)
// is not in the Mac target. Guarded here rather than listed in the Mac
// membership exceptions, so the file can stay in Core/Components.
#if os(iOS)

/// The face of one cell in a tier-D tool bar — a glyph over its label — and
/// the one way every tool bar marks the open tool (tierd-unify D1,
/// 2026-12-08): the open cell is white on a grey tile, the others dim; with
/// nothing open they all stay white. The editor's tool bar and Duo column,
/// the Video Studio's tool row, Duo bottom row and cover rail, and the
/// collage's group tabs all draw this; the bar owns the button, the size and
/// the traits.
///
/// The label fills whatever frame it is given, and the tile fills the label:
/// inset it (`.padding`) where the cell is wider than the tile should be.
struct ToolCellLabel: View {
    enum Mode: Equatable {
        /// Nothing in the bar is open: white.
        case idle
        /// This cell's tool or panel is open: white, semibold, on the tile.
        case open
        /// Another cell is open: dimmed, still tappable.
        case dimmed
        /// Inside a tool: the others are inert.
        case disabled
    }

    @Environment(\.theme) private var theme
    let systemImage: String
    let title: Text
    let state: Mode
    var labelSize: CGFloat = EditorTheme.Step.tiny.rawValue
    /// Overrides white for an idle or open cell — a destructive command.
    var tint: Color?

    init(systemImage: String, title: Text, state: Mode,
         labelSize: CGFloat = EditorTheme.Step.tiny.rawValue, tint: Color? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.state = state
        self.labelSize = labelSize
        self.tint = tint
    }

    init(systemImage: String, title: String, state: Mode,
         labelSize: CGFloat = EditorTheme.Step.tiny.rawValue, tint: Color? = nil) {
        self.init(systemImage: systemImage, title: Text(title), state: state, labelSize: labelSize, tint: tint)
    }

    /// The glyph's fixed box: the 19pt ramp step draws up to 22 tall.
    static let glyphBoxHeight: CGFloat = 22

    /// The state of one cell from whether it is open and whether any is.
    static func state(isOpen: Bool, anyOpen: Bool) -> Mode {
        if isOpen { return .open }
        return anyOpen ? .dimmed : .idle
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.xs) {
            // Fixed glyph box: a tall symbol (photo.badge.plus) otherwise
            // pushes its label lower than its neighbours'.
            Image(systemName: systemImage)
                .font(EditorTheme.font(.title, weight: state == .open ? .semibold : .regular))
                .frame(height: Self.glyphBoxHeight)
            title
                .font(EditorTheme.font(size: labelSize, weight: state == .open ? .semibold : .medium))
                .lineLimit(1)
                // Not `fixedSize()`: a German label longer than the cell
                // would draw over its neighbour instead of shrinking.
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle.app(AppTheme.Size.toolCellRadius)
                .fill(state == .open ? theme.tools.openCell : Color.clear)
        )
        .contentShape(Rectangle())
    }

    private var foreground: Color {
        switch state {
        case .idle, .open: tint ?? .white
        case .dimmed: theme.tools.glyphIdle
        case .disabled: theme.tools.glyphDisabled
        }
    }
}
#endif
