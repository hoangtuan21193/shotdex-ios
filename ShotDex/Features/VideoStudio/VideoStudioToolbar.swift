import SwiftUI

/// The always-present tool row under the timeline: the five tools that add
/// to the timeline, plus Look (FS-12.04 §2–3). Five 72×52 cells across the
/// width, no scrolling — five is all there is. The cell whose panel is open
/// sits on the grey tile and the others dim; tapping it again closes the panel and keeps it.
struct VideoStudioToolbar: View {
    @Environment(\.theme) private var theme
    @Bindable var model: VideoStudioModel
    let actions: VideoInspectorActions

    var body: some View {
        let rowCommands = commands
        let anyOpen = rowCommands.contains(where: \.isOpen)
        HStack(spacing: 0) {
            ForEach(rowCommands) { command in
                VideoToolbarCell(command: command, anyOpen: anyOpen)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, VideoStudioMetrics.toolRowInset)
        .frame(height: VideoStudioMetrics.toolbarHeight)
        .frame(maxWidth: .infinity)
        .background(theme.tools.panelSolid)
    }

    /// `true` where a media pool column stands beside the stage and can carry
    /// the *insert* commands — Resolve puts them on the library, not on a
    /// tool rail, because "add a clip" and "open the colour controls" are not
    /// the same kind of thing and should not look alike.
    var poolCarriesInserts = false

    /// What the row holds, in order: `VideoAddTool`'s one list.
    static func tools(poolCarriesInserts: Bool) -> [VideoAddTool] {
        poolCarriesInserts ? VideoAddTool.poolRow : VideoAddTool.bottomRow
    }

    var commands: [VideoCommand] {
        Self.tools(poolCarriesInserts: poolCarriesInserts).map { tool in
            VideoCommand(
                title: tool.title,
                systemImage: tool.systemImage,
                isOpen: Self.panel(for: tool).map { model.activeToolPanel == $0 } ?? false,
                identifier: "tool.\(tool)",
                action: action(for: tool)
            )
        }
    }

    /// A tool's panel is open, so the other cells of a bottom row dim
    /// (tierd-unify D1) — the Duo's bottom row and cover rail ask this.
    static func anyToolOpen(in model: VideoStudioModel) -> Bool {
        VideoAddTool.bottomRow.contains { tool in
            panel(for: tool).map { model.activeToolPanel == $0 } ?? false
        }
    }

    /// The panel a tool's cell opens, when it opens one.
    static func panel(for tool: VideoAddTool) -> VideoToolPanel? {
        switch tool {
        case .look: .look
        case .music: .music
        case .media: .media
        // Text opens its panel on the phone and the Duo (FS-12.04 §3,
        // decided 2026-10-11): Add Text, Auto Captions, the fonts used.
        case .text: .text
        case .sticker: nil
        }
    }

    private func action(for tool: VideoAddTool) -> () -> Void {
        switch tool {
        case .media: actions.onAddMedia
        case .text: { model.toggleToolPanel(.text) }
        case .sticker: actions.onAddSticker
        case .music: actions.onAddMusic
        case .look: { model.toggleToolPanel(.look) }
        }
    }
}

/// One tool cell: `ToolCellLabel` in a button — white on the grey tile
/// while its panel is open, the others dimmed (tierd-unify D1). The phone's
/// row draws 72×52; the Duo's bottom row and cover rail pass their own sizes
/// and say whether any cell in their row is open.
struct VideoToolbarCell: View {
    let command: VideoCommand
    var size: CGSize = VideoStudioMetrics.toolCellSize
    var labelSize: CGFloat = 10
    /// Another cell in the same row is open: this one dims.
    var anyOpen = false

    var body: some View {
        Button(action: command.action) {
            ToolCellLabel(
                systemImage: command.systemImage,
                title: Text(command.title),
                state: ToolCellLabel.state(isOpen: command.isOpen, anyOpen: anyOpen),
                labelSize: labelSize,
                tint: tintColor
            )
            .frame(width: size.width, height: size.height)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(command.isOpen ? .isSelected : [])
        .accessibilityIdentifier(command.identifier ?? "")
    }

    private var tintColor: Color? {
        switch command.tint {
        case .destructive: DataColors.timelineDestructive
        case .normal: nil
        }
    }
}
