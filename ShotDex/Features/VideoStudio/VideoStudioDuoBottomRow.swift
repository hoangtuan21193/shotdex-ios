import SwiftUI

/// The Duo inner display's bottom row, 56pt (FS-12.03 §4, board DI1): the
/// five tools from x 40, 72×50 apart by 4; on the right, ending at x 907,
/// the two-line Video Settings button and Export. Media, Text, Sticker and
/// Music add to the timeline; Look opens the whole video's look in the
/// column.
struct VideoStudioDuoBottomRow: View {
    @Environment(\.theme) private var theme
    /// FS-27 §5 (row 29f): the lock dot on Export after the free week.
    @Environment(AppDependencies.self) private var dependencies
    @Bindable var model: VideoStudioModel
    let actions: VideoInspectorActions

    private typealias Geometry = VideoStudioDeskGeometry

    var body: some View {
        // An item's session or the Media panel's (FS-12.09 §3): ✕ · name ·
        // ✓ takes Video Settings' and Export's place. Only an item makes
        // the tools inert.
        // The Duo's footer is narrow: a group reads "2 Clips" over "8.0s".
        let title = model.compactSessionFooterTitle
        let toolsInert = VideoAddTool.toolsAreInert(in: .duoInner, isSelecting: model.selectionTitle != nil)
        HStack(spacing: Geometry.duoToolGap) {
            // While an item is selected the tools stay where they are, at
            // white 30 % and taking no touches (FS-12.03 §4): the row does
            // not jump, and nothing is added behind an open session.
            ForEach(VideoAddTool.bottomRow) { tool in
                VideoToolbarCell(
                    command: command(for: tool),
                    size: Geometry.duoToolCell,
                    labelSize: 10,
                    anyOpen: VideoStudioToolbar.anyToolOpen(in: model)
                )
                .opacity(toolsInert ? 0.3 : 1)
                .allowsHitTesting(!toolsInert)
            }
            Spacer(minLength: 0)
            if let title {
                sessionGroup(title)
            } else {
                HStack(spacing: Geometry.duoSettingsToExportGap) {
                    VideoSettingsButton(model: model, style: .twoLine)
                        .minimumHitTarget(drawnHeight: Geometry.footerButton)
                    exportDisc
                }
            }
        }
        .padding(.leading, Geometry.duoToolLeading)
        .padding(.trailing, Geometry.duoRowTrailingInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.tools.panelSolid)
    }

    private func command(for tool: VideoAddTool) -> VideoCommand {
        VideoCommand(
            title: tool.title,
            systemImage: tool.systemImage,
            isOpen: VideoStudioToolbar.panel(for: tool).map { model.activeToolPanel == $0 } ?? false,
            identifier: "tool.\(tool)",
            action: {
                switch tool {
                case .media: actions.onAddMedia()
                case .text: model.toggleToolPanel(.text)
                case .sticker: actions.onAddSticker()
                case .music: actions.onAddMusic()
                case .look: model.toggleToolPanel(.look)
                }
            }
        )
    }

    /// ✕ · name · ✓ in place of Video Settings and Export, x 620–907: the
    /// session ends where the thumb of the right hand already is. Export is
    /// hidden — exporting half way through an open session would export
    /// something the user has not decided on.
    private func sessionGroup(_ title: VideoItemTitle.Lines) -> some View {
        HStack(spacing: 0) {
            Button { model.cancelSession() } label: {
                IconDisc("xmark", side: Geometry.footerButton, font: EditorTheme.font(.subhead, weight: .semibold),
                         glyph: Color.white, fill: Color.white.opacity(0.12))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(VideoStudioCopy.discardChanges)
            VStack(spacing: 1) {
                Text(title.name)
                    .font(EditorTheme.font(.callout, weight: .semibold))
                    .foregroundStyle(.white)
                Text(title.detail)
                    .font(EditorTheme.font(.caption, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            Button { model.commitSession() } label: {
                IconDisc("checkmark", side: Geometry.footerButton, font: EditorTheme.font(.button, weight: .semibold),
                         glyph: Color.black, fill: Color.white)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(VideoStudioCopy.keepChanges)
        }
        .frame(width: Geometry.duoSessionGroupWidth)
    }

    /// Export as the accent disc, drawn the size of the session's ✕/✓ that
    /// take its place (tierd-unify D2: one round accent on all three tools),
    /// touched at 44.
    private var exportDisc: some View {
        Button(action: actions.onExport) {
            IconDisc("square.and.arrow.down", side: Geometry.footerButton, font: EditorTheme.font(.headline, weight: .semibold),
                     glyph: theme.onAccentFill, fill: theme.accent)
                .unlockDot(dependencies.access.state.holdsPaidWork)
                // Grown to 44 by its touch shape alone: a bigger layout frame
                // would push Video Settings off the board's 9pt gap.
                .padding((AppTheme.Size.minTouch - Geometry.footerButton) / 2)
                .contentShape(Rectangle())
                .padding(-(AppTheme.Size.minTouch - Geometry.footerButton) / 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Export", comment: "Video Studio: renders the video and saves it"))
    }
}
