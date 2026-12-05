import SwiftUI

/// A selected item's command row (FS-12.04b §2): the first row of its panel,
/// 64×56 cells — glyph over a 10pt label — scrolling sideways with a 32pt
/// fade into the panel at whichever edge hides more cells. A lit section command sits on
/// white 14 %; Delete, always last, is drawn in the timeline's red.
struct VideoItemCommandRow: View {
    let commands: [VideoItemCommand]
    let isOn: (VideoItemCommand) -> Bool
    let isEnabled: (VideoItemCommand) -> Bool
    let perform: (VideoItemCommand) -> Void
    /// 10 on the phone and the Duo; 13 in the iPad's inspector.
    var inset: CGFloat = VideoStudioMetrics.itemCommandRowInset

    var body: some View {
        VideoOverflowScrollRow {
            HStack(spacing: VideoStudioMetrics.itemCommandGap) {
                ForEach(commands) { command in
                    cell(command)
                }
            }
            .padding(.horizontal, inset)
        }
        .frame(height: VideoStudioMetrics.itemCommandCell.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Commands", tableName: VideoStudioCopy.table, comment: "Video Studio: VoiceOver name of the selected item's row of commands"))
    }

    private func cell(_ command: VideoItemCommand) -> some View {
        let enabled = isEnabled(command)
        let lit = isOn(command)
        return Button {
            perform(command)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: command.systemImage)
                    .font(EditorTheme.font(size: 19, weight: .regular))
                    .frame(height: 22)
                Text(command.title)
                    .font(EditorTheme.font(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(tint(command, enabled: enabled))
            .frame(width: VideoStudioMetrics.itemCommandCell.width, height: VideoStudioMetrics.itemCommandCell.height)
            .background(
                RoundedRectangle(cornerRadius: VideoStudioMetrics.commandCellRadius, style: .continuous)
                    .fill(lit ? VideoStudioMetrics.openCellFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier("itemCommand.\(command.id)")
        .accessibilityAddTraits(lit ? .isSelected : [])
    }

    private func tint(_ command: VideoItemCommand, enabled: Bool) -> Color {
        guard enabled else { return .white.opacity(0.28) }
        return command.isDestructive ? DataColors.timelineDestructive : .white
    }
}

/// Which edges of a sideways row hide content (FS-12.04b §2): the leading
/// one once the row is scrolled off its start, the trailing one while more
/// lies past the end. A point of slack keeps a row that just fits — or a
/// bounce — from flickering a fade.
enum VideoScrollOverflow {
    struct Edges: Equatable {
        var leading = false
        var trailing = false
    }

    static func edges(contentMinX: CGFloat, contentWidth: CGFloat, viewportWidth: CGFloat) -> Edges {
        let slack: CGFloat = 1
        let offset = -contentMinX
        return Edges(
            leading: offset > slack,
            trailing: contentWidth - offset - viewportWidth > slack
        )
    }
}

/// A sideways-scrolling row whose edges fade into the panel only where
/// cells are hidden — the cue that the row scrolls, gone once it cannot
/// scroll further that way. The command row and Motion's tiles.
struct VideoOverflowScrollRow<Content: View>: View {
    @Environment(\.theme) private var theme
    var fadeWidth: CGFloat = VideoStudioMetrics.itemCommandFade
    /// The surface the row sits on: the panel here, a card elsewhere
    /// (the Duplicates wide row).
    /// `nil` = the tools panel slab.
    var fadeColor: Color?
    @ViewBuilder let content: Content

    @State private var edges = VideoScrollOverflow.Edges()
    // Plain storage, not view state: they change every scrolled frame and
    // only `edges`, which changes at the ends, should redraw the row.
    @State private var geometry = Geometry()

    private final class Geometry {
        var viewportWidth: CGFloat = 0
        var contentFrame: CGRect = .zero
    }

    private static var space: String { "videoOverflowRow" }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: VideoOverflowContentFrameKey.self,
                            value: proxy.frame(in: .named(Self.space))
                        )
                    }
                }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            geometry.viewportWidth = width
            update()
        }
        .onPreferenceChange(VideoOverflowContentFrameKey.self) { frame in
            geometry.contentFrame = frame
            update()
        }
        .overlay(alignment: .leading) { fade(toLeading: true).opacity(edges.leading ? 1 : 0) }
        .overlay(alignment: .trailing) { fade(toLeading: false).opacity(edges.trailing ? 1 : 0) }
        .animation(EditorTheme.animation, value: edges)
    }

    private func update() {
        guard geometry.viewportWidth > 0 else { return }
        let next = VideoScrollOverflow.edges(
            contentMinX: geometry.contentFrame.minX,
            contentWidth: geometry.contentFrame.width,
            viewportWidth: geometry.viewportWidth
        )
        if next != edges { edges = next }
    }

    private func fade(toLeading: Bool) -> some View {
        LinearGradient(
            colors: [(fadeColor ?? theme.tools.panelSolid).opacity(0), fadeColor ?? theme.tools.panelSolid],
            startPoint: toLeading ? .trailing : .leading,
            endPoint: toLeading ? .leading : .trailing
        )
        .frame(width: fadeWidth)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct VideoOverflowContentFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}
