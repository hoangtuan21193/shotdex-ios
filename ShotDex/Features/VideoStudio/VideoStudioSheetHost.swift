import SwiftUI
import ShotDexKit

/// The callbacks the sheets fire for actions that need a picker or a full-screen
/// editor the screen owns.
struct VideoInspectorActions {
    var onExport: () -> Void
    var onBack: () -> Void
    var onAddMedia: () -> Void
    var onReplaceClip: () -> Void
    var onAddText: () -> Void
    var onAddSticker: () -> Void
    var onAddMusic: () -> Void
    var onReplaceMusic: (UUID) -> Void
    var onEditText: (PhotoOverlay) -> Void
    var onPickFont: () -> Void
    /// Add Music from Files… in the Music panel.
    var onImportMusic: () -> Void = {}
    /// A caption's Expand Text Field: the full-screen editor (FS-12.14 §5).
    var onEditCaption: (UUID) -> Void = { _ in }
}

/// The contextual bottom sheet: a title row naming what is selected, the params
/// for it, and its command band. One sheet reskins for every target — selecting
/// a different object swaps the content in place rather than dismissing and
/// re-presenting. With nothing selected the sheet carries a project-wide tool
/// instead (ratio, filter, adjustments, master volume, background).
struct VideoStudioSheetHost: View {
    @Environment(\.theme) private var theme
    /// The same contents in the two shapes the window can give them.
    enum Layout {
        /// Full width, fixed tiers: the phone's band, and the panel docked
        /// under the timeline on a portrait tablet.
        case band
        /// A narrow column beside the stage, as Final Cut, LumaFusion and
        /// Resolve all put their inspector on a wide screen. Nothing is a
        /// fixed height here — a column is read top to bottom and scrolls.
        case column
        /// The iPad portrait dock: as wide as the window and 324 tall, so a
        /// clip's controls stand in three columns that are all seen at once
        /// rather than one panel that scrolls (FS-12.03 §3).
        case dock
    }

    @Bindable var model: VideoStudioModel
    let actions: VideoInspectorActions
    var layout: Layout = .band
    @Environment(\.videoStudioWindowClass) private var windowClass
    /// The user's songs, for the Music panel.
    var importedMusic: ImportedMusicStore?
    /// A column that is always there (iPad, Duo inner) shows the whole
    /// video's Look when nothing is selected and no tool is open (FS-12.03
    /// §1): the space is spent on what the whole video most often needs.
    var showsIdleLook = false
    /// Tools offered in the idle Look's title — the iPad portrait dock's
    /// Media · Text · Sticker · Music (FS-12.03 §3).
    var idleTools: [VideoAddTool] = []
    /// The iPad's inspector column, whose content already starts under the
    /// toolbar at 80: the command row sits at its top, 13 in (FS-12.03 §2).
    var isDeskInspector = false

    /// The selected item's command row: at the top of the iPad inspector's
    /// content, 13 in; 9 under the portrait dock's top, 16 in; 10 and 10
    /// everywhere else.
    private var commandRowInset: CGFloat {
        if isDeskInspector { return VideoStudioDeskGeometry.inspectorCommandInset }
        return layout == .dock ? VideoStudioDeskGeometry.dockInset : VideoStudioMetrics.itemCommandRowInset
    }

    /// The iPad's inspector or dock: pop-ups instead of chips, Title Case
    /// section titles, 44pt controls (FS-12.04b §6, the Mac-style canvas).
    private var isDesk: Bool { isDeskInspector || layout == .dock }

    private var commandRowTop: CGFloat {
        if isDeskInspector { return 0 }
        // Pulled down to 78 (FS-12.07b §4): the row sits right under the
        // grabber — 17 + 56 + 5.
        if isCollapsed { return grabberOverlays ? VideoStudioMetrics.itemCommandRowTop : 0 }
        return layout == .dock ? VideoStudioDeskGeometry.dockCommandRowTop : VideoStudioMetrics.itemCommandRowTop
    }
    /// A project of server photos, for Export Video's destination.
    var server: ServerVideoStudioLaunch?
    var onServerExported: () -> Void = {}
    /// The phone draws the grabber over the panel's top padding rather than
    /// above it (boards P2, P9_Collapsed: the command row 10 under the
    /// panel's top, pulled down or not).
    var grabberOverlays = false
    /// The item's panel pulled down to its 78pt strip, as the caller's
    /// layout decided it (the Duo cover, a phone project with no slice) —
    /// not the session's flag alone, which outlives a fold or a ratio
    /// change into a layout that cannot pull down.
    var isCollapsed = false

    var body: some View {
        Group {
            if model.isShortcutListInPanel {
                // The keyboard's list (FS-12.17b §4): in the panel's place,
                // over whatever the panel was showing, until ✕ or Esc.
                VideoShortcutListCard(model: model)
            } else if model.mediaPickPurpose == .replaceClip {
                // Replace (FS-12.04b §4): Media in single-pick mode, in the
                // clip's own place — the clip's ✕ / ✓ stays.
                VideoMediaPanel(model: model)
            } else if showsIdleLook, layout == .dock, model.compare != nil, model.inspectorTarget == .none, model.activeToolPanel == nil {
                // iPad portrait: Look · Compare · Adjust (FS-12.15 §4).
                VideoCompareDock(model: model)
            } else if showsIdleLook, model.inspectorTarget == .none, model.activeToolPanel == nil {
                idleLook
            } else if model.inspectorTarget == .none, model.activeToolPanel == .look {
                lookToolPanel
            } else if model.inspectorTarget == .none, model.activeToolPanel == .music, let importedMusic {
                musicPanel(importedMusic)
            } else if model.inspectorTarget == .none, model.activeToolPanel == .text {
                textPanel
            } else if model.inspectorTarget == .none, model.activeToolPanel == .media {
                VideoMediaPanel(model: model)
            } else if model.inspectorTarget == .none, model.activeToolPanel == .videoSettings {
                VideoSettingsPanel(model: model)
            } else if model.inspectorTarget == .none, model.activeToolPanel == .export {
                VideoExportPanel(model: model, server: server, onServerExported: onServerExported)
            } else {
                switch layout {
                case .band: bandBody
                case .column, .dock: columnBody
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.tools.panelSolid)
        .animation(EditorTheme.animation, value: model.inspectorTarget)
        .animation(EditorTheme.animation, value: model.activeToolPanel)
    }

    /// The Music panel (board P4): a 46pt title — glyph, "Add Music", ✕ —
    /// over Video sound, Add Music from Files… and My Music. The bottom row
    /// keeps its five tools while it is open.
    private func musicPanel(_ importedMusic: ImportedMusicStore) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle.app(AppTheme.Radius.sm)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 24, height: 24)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(EditorTheme.font(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                Text(VideoStudioCopy.addMusic)
                    .font(EditorTheme.font(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
                // ✕ throws away everything changed since the panel opened —
                // Video sound included — and leaves no undo step behind
                // (FS-12.04 §4). Closing any other way keeps.
                Button {
                    model.cancelSession()
                } label: {
                    Image(systemName: "xmark")
                        .font(EditorTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VideoStudioCopy.discardChanges)
            }
            .padding(.leading, AppTheme.Size.toolPanelMargin)
            .padding(.trailing, VideoStudioMetrics.CornerPanelHead.for(windowClass).trailing)
            .frame(height: VideoStudioMetrics.musicPanelTitleHeight)
            // The Duo's inner column runs into the display's top-right
            // corner: the head comes down and the ✕ in, clear of the curve.
            .padding(.top, VideoStudioMetrics.CornerPanelHead.for(windowClass).top)
            .overlay(alignment: .bottom) { Hairline(.panelDivider) }
            VideoMusicPanelContent(model: model, importedMusic: importedMusic, onImport: actions.onImportMusic)
        }
    }

    /// The Text tool's panel (FS-12.04 §3–4, boards TX_P_TextPanel,
    /// TX_DC_TextPanel, TX_DI_TextPanel): a 46pt title — glyph, "Text", ✕
    /// — over Add Text, Auto Captions and the fonts used; the Duo's inner
    /// column has no title (its Music has one, inset from the corner).
    /// Opening it changes
    /// nothing, so ✕ only closes.
    private var textPanel: some View {
        VStack(spacing: 0) {
            if layout == .band {
                HStack(spacing: 8) {
                    RoundedRectangle.app(AppTheme.Radius.sm)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 24, height: 24)
                        .overlay {
                            Image(systemName: VideoToolPanel.text.systemImage)
                                .font(EditorTheme.font(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .accessibilityHidden(true)
                    Text(VideoStudioCopy.textPanelTitle)
                        .font(EditorTheme.font(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button {
                        model.cancelSession()
                    } label: {
                        Image(systemName: "xmark")
                            .font(EditorTheme.font(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(VideoStudioCopy.close)
                }
                .padding(.leading, AppTheme.Size.toolPanelMargin)
                .padding(.trailing, AppTheme.Spacing.sm)
                .frame(height: VideoStudioMetrics.musicPanelTitleHeight)
                .overlay(alignment: .bottom) { Hairline(.panelDivider) }
            }
            VideoTextToolContent(
                model: model,
                panelInset: VideoStudioMetrics.TextPanel.inset(windowClass),
                panelTopGap: VideoStudioMetrics.TextPanel.topGap(windowClass),
                onAddText: { font in model.addTextFromPanel(font: font) },
                onAutoCaptions: { Task { await model.startAutoCaptionsFromPanel() } }
            )
        }
    }

    /// "Look · Whole video" over the Look controls, with no ✕ or ✓: nothing
    /// was opened, so there is no session to end — each change is its own
    /// undo step.
    private var idleLook: some View {
        VStack(spacing: 0) {
            if layout == .dock {
                dockLookTitle
                Color.clear.frame(height: VideoStudioDeskGeometry.dockColumnsTop - VideoStudioDeskGeometry.dockCommandRowTop - VideoStudioDeskGeometry.dockButtonSize.height)
            } else if isDeskInspector {
                inspectorLookTitle
            } else {
                lookTitle(showsSessionButtons: false)
            }
            VideoLookPanel(model: model, usesTallScopes: layout != .band)
        }
    }

    /// The iPad inspector's head with nothing selected (board IL1_Main,
    /// F5_IL_Looks): "Look" 20 · "Whole video" 15 at the content's top, 36
    /// tall — no glyph, no buttons: nothing was opened, nothing to end.
    private var inspectorLookTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(VideoStudioCopy.look)
                .font(EditorTheme.font(size: 20, weight: .semibold))
                .foregroundStyle(.white)
            Text(model.lookSubtitle)
                .font(EditorTheme.font(size: 15))
                .foregroundStyle(theme.tools.secondaryText)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(height: 36, alignment: .top)
    }

    /// The portrait dock's head with nothing selected (FS-12.03 §3, board
    /// IP1_Main): "Look" 20 · "Whole video", and the four ways to add —
    /// Media · Text · Sticker · Music, 104×44, 8 apart — on the right.
    private var dockLookTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(VideoStudioCopy.look)
                .font(EditorTheme.font(size: 20, weight: .semibold))
                .foregroundStyle(.white)
            Text(model.lookSubtitle)
                .font(EditorTheme.font(size: 15))
                .foregroundStyle(theme.tools.secondaryText)
            Spacer(minLength: 0)
            HStack(spacing: VideoStudioDeskGeometry.dockButtonGap) {
                ForEach(idleTools) { tool in
                    idleToolButton(tool)
                }
            }
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 7 }
        }
        .lineLimit(1)
        .padding(.horizontal, VideoStudioDeskGeometry.dockInset)
        .frame(height: VideoStudioDeskGeometry.dockButtonSize.height)
        .padding(.top, VideoStudioDeskGeometry.dockCommandRowTop)
    }

    /// The Look tool's panel (FS-12.06c §3, board F5_P_Looks): a 46pt title
    /// — glyph, "Look", "Whole video", ✕, ✓ — over the panel (57 on the Duo
    /// inner, whose head clears the display corner; board F5_DI_Looks). No compare
    /// button: the board draws none, and the phone's Before and After comes
    /// with FS-12.15 (board F7_P_BeforeAfter).
    private var lookToolPanel: some View {
        VStack(spacing: 0) {
            lookTitle(showsSessionButtons: true)
            VideoLookPanel(model: model, usesTallScopes: layout != .band)
        }
    }

    private func lookTitle(showsSessionButtons: Bool) -> some View {
        let head: VideoStudioMetrics.CornerPanelHead = showsSessionButtons ? .for(windowClass) : .standard
        return HStack(spacing: 8) {
            RoundedRectangle.app(AppTheme.Radius.sm)
                .fill(Color.white.opacity(0.20))
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: VideoToolPanel.look.systemImage)
                        .font(EditorTheme.font(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                }
            Text(VideoStudioCopy.look)
                .font(EditorTheme.font(size: 14.5, weight: .semibold))
                .foregroundStyle(.white)
            Text(model.lookSubtitle)
                .font(EditorTheme.font(size: 11.5))
                .foregroundStyle(.white.opacity(0.35))
            Spacer(minLength: 0)
            ForEach(idleTools) { tool in
                idleToolButton(tool)
            }
            if showsSessionButtons, windowClass == .phone || windowClass == .duoCover {
                VideoLookCompareButton(model: model)
            }
            if showsSessionButtons {
                Button {
                    model.cancelSession()
                } label: {
                    Image(systemName: "xmark")
                        .font(EditorTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VideoStudioCopy.discardChanges)
                Button {
                    model.commitSession()
                } label: {
                    Image(systemName: "checkmark")
                        .font(EditorTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(VideoStudioCopy.keepChanges))
            }
        }
        .lineLimit(1)
        .padding(.leading, AppTheme.Size.toolPanelMargin)
        .padding(.trailing, head.trailing)
        .frame(height: VideoStudioMetrics.musicPanelTitleHeight)
        // With ✕ and ✓ at the Duo inner column's top-right the head comes
        // down and in, clear of the display's corner (board F5_DI_Looks);
        // the idle title has nothing there and stays put (DI1_Main).
        .padding(.top, head.top)
    }

    /// One of the dock's add buttons: glyph and name, 104×44, radius 12.
    private func idleToolButton(_ tool: VideoAddTool) -> some View {
        Button {
            switch tool {
            case .media: actions.onAddMedia()
            case .text: actions.onAddText()
            case .sticker: actions.onAddSticker()
            case .music: actions.onAddMusic()
            case .look: break
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tool.systemImage)
                    .font(EditorTheme.font(size: 17, weight: .medium))
                Text(tool.title)
                    .font(EditorTheme.font(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(width: VideoStudioDeskGeometry.dockButtonSize.width, height: VideoStudioDeskGeometry.dockButtonSize.height)
            .background(
                RoundedRectangle(cornerRadius: VideoStudioDeskGeometry.dockButtonRadius, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bandBody: some View {
        Group {
            if model.inspectorTarget != .none {
                itemBody
            } else {
                VStack(spacing: 0) {
                    titleRow
                        .frame(height: VideoStudioMetrics.sheetTitleHeight)
                        .overlay(alignment: .bottom) { Hairline(.panelDivider) }
                    paramZone
                        .frame(height: VideoStudioMetrics.sheetParamHeight)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var columnBody: some View {
        Group {
            if model.inspectorTarget != .none {
                itemBody
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        titleRow
                            .frame(minHeight: VideoStudioMetrics.sheetTitleHeight)
                            .padding(.top, AppTheme.Spacing.sm)
                            .overlay(alignment: .bottom) { Hairline(.panelDivider) }
                        paramZone
                            .padding(.top, AppTheme.Spacing.sm)
                    }
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    /// A selected item's panel (FS-12.04b): its command row first — the
    /// same row on every layout, never a grid — a 1pt rule, then its
    /// controls. No title row and no trash: the name is in ✕ · name · ✓
    /// and Delete is the row's last cell.
    private var itemBody: some View {
        VStack(spacing: 0) {
            VideoItemCommandRow(
                commands: rowCommands,
                isOn: { model.isItemCommandOn($0) },
                isEnabled: { model.isItemCommandEnabled($0) },
                perform: perform,
                inset: commandRowInset
            )
            .padding(.top, commandRowTop)
            // Pulled down to the 78pt strip (FS-12.07 §3, FS-12.07b §4): the
            // row is all there is. The rule and the controls under it would
            // only push the strip taller than its 78 (measured on the phone:
            // the strip and its footer stood 18pt too high).
            if isCollapsed {
                Spacer(minLength: 0)
            } else {
                itemControls
            }
        }
    }

    @ViewBuilder
    private var itemControls: some View {
        if let note = model.itemCommandNote {
            Text(note)
                .font(EditorTheme.font(size: 11))
                .foregroundStyle(.white.opacity(0.35))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, VideoStudioMetrics.itemCommandRowInset)
                .padding(.top, 2)
        }
        if layout == .dock {
            // The dock's columns start 12 under the row (y 1129 on the
            // boards), no rule: the dock's own top rule is enough.
            Color.clear.frame(height: VideoStudioDeskGeometry.dockParamTop - VideoStudioDeskGeometry.dockCommandRowTop - VideoStudioMetrics.itemCommandCell.height)
        } else {
            Hairline(.panelDivider)
                .padding(.top, AppTheme.Spacing.xs)
                .padding(.bottom, 4)
        }
        if model.inspectorTarget == .clip || model.inspectorTarget == .clips, model.activeItemCommand == .look {
            // Look (FS-12.06c §3): the clip's own look block takes the
            // panel, as Trim's chips take it for a cut.
            VideoLookPanel(model: model, mode: .clip, usesTallScopes: layout != .band)
                .frame(maxHeight: .infinity, alignment: .top)
        } else if layout == .dock, model.inspectorTarget == .clip, model.isFrameTrimming, let clip = model.selectedClip {
            dockTrimColumns(clip)
        } else if layout == .dock, model.inspectorTarget == .clip, let clip = model.selectedClip {
            dockClipColumns(clip)
        } else {
            paramZone
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    /// The frame trim in the portrait dock (FS-12.17 §4, board
    /// F6_IP_PencilTrim): four columns of 238, 16 apart — Trim (Start /
    /// End to Playhead) │ Speed · Volume │ Pencil │ Precision.
    private func dockTrimColumns(_ clip: VideoClip) -> some View {
        let metrics = VideoStudioDeskGeometry.self
        return HStack(alignment: .top, spacing: metrics.dockTrimColumnGap) {
            deskTrimBlock(clip)
                .frame(width: metrics.dockTrimColumnWidth, alignment: .topLeading)
            deskTrimLengthRows(clip)
                .frame(width: metrics.dockTrimColumnWidth, alignment: .topLeading)
            VideoPencilBlock()
                .frame(width: metrics.dockTrimColumnWidth, alignment: .topLeading)
            VideoPrecisionBlock(style: .desk)
                .frame(width: metrics.dockTrimColumnWidth, alignment: .topLeading)
        }
        .padding(.horizontal, metrics.dockInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: metrics.dockParamHeight, alignment: .top)
    }

    /// Speed · Volume (a still: Duration) in a 238 column: the label column
    /// 64, the speed presets the column's width (board F6_IP_PencilTrim).
    @ViewBuilder
    private func deskTrimLengthRows(_ clip: VideoClip) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if clip.kind == .video {
                DeskSliderRow(
                    label: String(localized: "Speed", table: VideoStudioCopy.table, comment: "Video Studio clip panel: label of the playback-rate chips"),
                    value: clip.speed, range: VideoClip.speedRange,
                    valueText: clip.speed.formatted(.number.precision(.significantDigits(1...3))) + "×",
                    anchor: VideoClip.speedRange.lowerBound,
                    labelWidth: VideoStudioDeskGeometry.dockTrimLabelWidth,
                    model: model,
                    set: { model.setSpeed(($0 * 20).rounded() / 20, for: clip.id) },
                    reset: { model.pushUndo(); model.setSpeed(1, for: clip.id) }
                )
                DeskSpeedPresets(speed: clip.speed) { speed in
                    guard abs(clip.speed - speed) > 0.001 else { return }
                    model.pushUndo()
                    model.setSpeed(speed, for: clip.id)
                }
                DeskVolumeRow(
                    isMuted: clip.isMuted, volume: clip.volume, model: model,
                    toggleMute: { model.toggleClipMuted(clip.id) },
                    set: { model.setClipVolume($0, for: clip.id) },
                    reset: { model.pushUndo(); model.setClipVolume(1, for: clip.id) }
                )
                .padding(.leading, -DeskRowMetrics.muteGap)
                .padding(.top, 4)
            } else {
                DeskSliderRow(
                    label: String(localized: "Duration", table: VideoStudioCopy.table, comment: "Video Studio clip panel: how long a still stays on screen"),
                    value: clip.photoDuration, range: VideoClip.photoDurationRange,
                    valueText: String(format: "%.1fs", clip.photoDuration),
                    labelWidth: VideoStudioDeskGeometry.dockTrimLabelWidth,
                    model: model,
                    set: { model.setPhotoDuration($0, for: clip.id) },
                    reset: { model.pushUndo(); model.setPhotoDuration(VideoClip.defaultPhotoDuration, for: clip.id) }
                )
            }
        }
    }

    /// The iPad's Trim block in the frame trim: "Trim", Start to Playhead
    /// and End to Playhead 238×44, and how else to cut.
    private func deskTrimBlock(_ clip: VideoClip) -> some View {
        let isAvailable = model.trimChipsUnavailable == nil
        return VStack(alignment: .leading, spacing: 0) {
            Text(VideoStudioCopy.trim)
                .font(EditorTheme.font(size: DeskRowMetrics.headerSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(height: 24, alignment: .leading)
            VStack(spacing: 6) {
                deskTrimButton(VideoStudioCopy.startToPlayhead, systemImage: "arrow.left.to.line", isEnabled: isAvailable) { trim(.start) }
                deskTrimButton(VideoStudioCopy.endToPlayhead, systemImage: "arrow.right.to.line", isEnabled: isAvailable) { trim(.end) }
            }
            .padding(.top, 2)
            Text(isAvailable ? VideoStudioCopy.dragEdgesHint : VideoStudioCopy.movePlayheadIntoClip)
                .font(EditorTheme.font(size: 13))
                .foregroundStyle(.white.opacity(0.35))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    private func deskTrimButton(_ title: String, systemImage: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage).font(EditorTheme.font(size: 15, weight: .medium))
                Text(title).font(EditorTheme.font(size: 15, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.28))
            .frame(height: AppTheme.Size.minTouch)
            .background(RoundedRectangle.app(VideoStudioMetrics.commandCellRadius).fill(Color.white.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(title)
    }

    /// A clip's controls in the dock's three columns: Duration · Speed ·
    /// Volume | FADE | MOTION (FS-12.03 §3). Each column is a third of the
    /// dock — 344 on a 1032 window — and 190 tall.
    private func dockClipColumns(_ clip: VideoClip) -> some View {
        let sections = VideoClipPanelSections.sections(for: clip.kind, leading: model.activeItemCommand)
        let columns: [[VideoClipPanelSection]] = [
            sections.filter { $0 != .fade && $0 != .motion },
            sections.filter { $0 == .fade },
            sections.filter { $0 == .motion },
        ]
        func column(_ index: Int) -> some View {
            ScrollView(showsIndicators: false) {
                // Rows sit flush in the dock's columns: each row is 44 and
                // carries its own gap (board IP2).
                VStack(alignment: .leading, spacing: 0) {
                    if index == 0, model.activeItemCommand == .trim { trimBlock(clip) }
                    ForEach(columns[index], id: \.self) { section in
                        clipSection(section, clip)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        return GeometryReader { geo in
            if VideoStudioDeskGeometry.dockColumnCount(width: geo.size.width) == 3 {
                // Three columns of 312, 32 apart, 16 in (FS-12.03 §3):
                // Speed · Volume | Fade | Motion, all seen at once.
                DockColumns(gap: VideoStudioDeskGeometry.dockColumnGap) {
                    column(0)
                } second: {
                    column(1)
                } third: {
                    column(2)
                }
            } else {
                // Split View under 600: two columns and a sideways scroll.
                let width = VideoStudioDeskGeometry.dockColumnWidth(width: geo.size.width)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<3, id: \.self) { index in
                            column(index).frame(width: width, height: VideoStudioDeskGeometry.dockParamHeight, alignment: .top)
                        }
                    }
                }
            }
        }
        .frame(height: VideoStudioDeskGeometry.dockParamHeight)
    }

    /// The selected item's row — on the Duo's inner display, while a
    /// clip's edge is being trimmed, opened by −1 · +1 · Frame Zoom · Trim
    /// (FS-12.17 §4).
    private var rowCommands: [VideoItemCommand] {
        let row = model.selectedItemCommands
        guard windowClass == .duoInner, model.isFrameTrimming else { return row }
        return VideoItemCommand.duoInnerTrimRow(row)
    }

    /// Where the Trim cell opens the frame trim instead of its two chips:
    /// the Duo's inner display (no chips there, FS-12.04b §4) and the iPad
    /// (chips and Pencil side by side, FS-12.17 §4).
    private var trimCellOpensFrameTrim: Bool {
        let opensTrim: [VideoStudioWindowClass] = [.duoInner, .iPadLandscape, .iPadPortrait]
        return windowClass.map(opensTrim.contains) == true && model.inspectorTarget == .clip
    }

    private func perform(_ command: VideoItemCommand) {
        if command == .trim, trimCellOpensFrameTrim {
            model.toggleFrameTrimFromCell()
            return
        }
        if command.isSection {
            model.toggleItemSection(command)
            return
        }
        switch command {
        case .minusFrame, .plusFrame:
            if model.stepFrameTrim(command == .minusFrame ? -1 : 1), VideoInputPreferences.shared.frameStepHaptics {
                UISelectionFeedbackGenerator().selectionChanged()
            }
        case .frameZoom:
            model.toggleFrameZoom()
        case .split:
            if model.inspectorTarget == .caption { model.splitSelectedCaption() } else { model.splitClipUnderPlayhead() }
        case .merge:
            model.mergeSelectedCaption()
        case .replace:
            if let id = model.selectedMusicID {
                actions.onReplaceMusic(id)
            } else {
                actions.onReplaceClip()
            }
        case .freeze:
            model.freezeUnderPlayhead()
        case .duplicate:
            switch model.inspectorTarget {
            case .clip: model.duplicateSelectedClip()
            case .text: model.duplicateSelectedOverlay()
            case .music: model.duplicateSelectedMusic()
            case .clips: model.duplicateGroup()
            case .caption, .none: break
            }
        case .rotate:
            model.pushUndo()
            model.rotateClockwise()
        case .move:
            model.toggleGroupPlacing()
        case .addTrack:
            actions.onAddMusic()
        case .delete:
            switch model.inspectorTarget {
            case .clip: if let id = model.selectedClipID { model.deleteClip(id) }
            case .text: model.deleteSelectedOverlay()
            case .music: if let id = model.selectedMusicID { model.removeMusicTrack(id) }
            case .clips: model.deleteGroup()
            case .caption: model.deleteSelectedCaption()
            case .none: break
            }
        default:
            break
        }
    }

    // MARK: Title row

    @ViewBuilder
    private var titleRow: some View {
        HStack(spacing: 10) {
            badge
            VStack(alignment: .leading, spacing: 1) {
                Text(titleText).font(EditorTheme.font(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if let subtitle = subtitleText {
                    Text(subtitle).font(EditorTheme.font(size: 11)).foregroundStyle(theme.tools.dimText).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            titleButtons
        }
        .padding(.horizontal, AppTheme.Size.toolPanelMargin)
    }

    private var badge: some View {
        let (symbol, active) = badgeSymbol
        return RoundedRectangle(cornerRadius: VideoStudioMetrics.trackRadius, style: .continuous)
            .fill(active ? DataColors.timelineSelection.opacity(0.18) : Color.white.opacity(0.06))
            .frame(width: 22, height: 22)
            .overlay {
                Image(systemName: symbol)
                    .font(EditorTheme.font(size: 12, weight: .medium))
                    .foregroundStyle(active ? DataColors.timelineSelection : theme.tools.dimText)
            }
    }

    private var badgeSymbol: (String, Bool) {
        switch model.inspectorTarget {
        case .clip:
            switch model.selectedClip?.kind {
            case .video: ("film", true)
            case .freeze: ("snowflake", true)
            default: ("photo", true)
            }
        case .text: (model.selectedOverlay?.kind == .image ? "photo" : "textformat", true)
        case .music: ("music.note", true)
        case .clips: ("square.stack", true)
        case .caption: ("captions.bubble", true)
        case .none: (model.activeToolPanel?.systemImage ?? "slider.horizontal.3", false)
        }
    }

    private var titleText: String {
        switch model.inspectorTarget {
        case .clip:
            switch model.selectedClip?.kind {
            case .video: String(localized: "Video")
            case .freeze: String(localized: "Freeze")
            default: String(localized: "Photo")
            }
        case .text: model.selectedOverlay?.kind == .image
            ? String(localized: "Sticker")
            : (model.selectedOverlay?.text.isEmpty == false ? model.selectedOverlay!.text : String(localized: "Text"))
        case .music: model.selectedMusicTrack?.displayName ?? String(localized: "Music")
        case .clips: model.selectionTitle?.name ?? ""
        case .caption: VideoStudioCopy.captions
        case .none: model.activeToolPanel?.title ?? String(localized: "Project")
        }
    }

    private var subtitleText: String? {
        switch model.inspectorTarget {
        case .clip, .clips:
            // "6.2s · video": the length, and what kind of clip it is.
            return model.selectionTitle?.detail
        case .text, .caption: return nil
        case .music:
            guard let music = model.selectedMusicTrack else { return nil }
            return String(format: "%.1fs → %.1fs", music.start, music.end)
        case .none: return "\(model.recipe.clips.count) clips · \(model.recipe.aspect.displayName)"
        }
    }

    /// Buttons on a tool panel's title row. An item's panel has no title
    /// row: Delete is the last cell of its command row.
    @ViewBuilder
    private var titleButtons: some View {
        switch model.inspectorTarget {
        case .clip, .clips, .text, .music, .caption:
            EmptyView()
        case .none:
            switch model.activeToolPanel {
            case .look, .music, .media, .videoSettings, .export, .text, nil: EmptyView()
            }
        }
    }

    // MARK: Param zone

    @ViewBuilder
    private var paramZone: some View {
        switch model.inspectorTarget {
        case .clip: clipParams
        case .clips: groupParams
        case .text: textParams
        case .music: musicParams
        case .caption: VideoCaptionsPanel(model: model, actions: actions, shape: isDeskInspector ? .inspector : layout == .dock ? .dock : .band)
        case .none: globalParams
        }
    }

    /// The clip's controls, section by section (`VideoClipPanelSections`):
    /// a video gets Speed · Volume · Fade · Motion, a still Duration · Fade ·
    /// Motion.
    @ViewBuilder
    private var clipParams: some View {
        if let clip = model.selectedClip {
            ScrollView(showsIndicators: false) {
                // The iPad's rows are 44 tall and set their own gaps (IL2,
                // IP2); the phone and the Duo keep 4 between rows.
                VStack(alignment: .leading, spacing: isDesk ? 0 : 4) {
                    if isDeskInspector, model.isFrameTrimming {
                        // The landscape inspector stacks what the portrait
                        // dock spreads in four columns (FS-12.17 §4).
                        deskTrimBlock(clip)
                            .padding(.horizontal, deskInset)
                            .padding(.top, 8)
                        ForEach(VideoClipPanelSections.sections(for: clip.kind, leading: nil).filter { $0 == .speed || $0 == .volume || $0 == .duration }, id: \.self) { section in
                            clipSection(section, clip)
                        }
                        VideoPencilBlock()
                            .padding(.horizontal, deskInset)
                            .padding(.top, 12)
                        VideoPrecisionBlock(style: .desk)
                            .padding(.horizontal, deskInset)
                            .padding(.top, 12)
                    } else if windowClass == .duoInner, model.isFrameTrimming {
                        // The Duo's column while trimming (board
                        // F6_DI_TouchTrim): the clip's length controls,
                        // then PRECISION and how the trim works.
                        ForEach(VideoClipPanelSections.sections(for: clip.kind, leading: nil).filter { $0 == .speed || $0 == .volume || $0 == .duration }, id: \.self) { section in
                            clipSection(section, clip)
                        }
                        VideoPrecisionBlock(style: .column)
                    } else {
                    if model.activeItemCommand == .trim { trimBlock(clip) }
                    ForEach(
                        VideoClipPanelSections.sections(for: clip.kind, leading: model.activeItemCommand),
                        id: \.self
                    ) { section in
                        clipSection(section, clip)
                        // While a bed snaps, the iPad's clip inspector says
                        // so under the clip's length controls (F2_IL).
                        if isDesk, section == (clip.kind == .video ? .volume : .duration),
                           let bed = model.snapSource {
                            VideoBeatsPanel(model: model, music: bed, isDesk: true, isClipSection: true)
                        }
                    }
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder
    private func clipSection(_ section: VideoClipPanelSection, _ clip: VideoClip) -> some View {
        if isDesk {
            deskClipSection(section, clip)
        } else {
            phoneClipSection(section, clip)
        }
    }

    /// The iPad's clip rows, Mac style (FS-12.03 §2, FS-12.04b §5, boards
    /// IL2/IP2): label · slider · value at 17/15pt, Speed's slider over a
    /// 0.5× · 1× · 2× · 4× segmented control, Volume behind a 40pt round
    /// speaker, "Fade" and "Motion" as 15pt headers.
    @ViewBuilder
    private func deskClipSection(_ section: VideoClipPanelSection, _ clip: VideoClip) -> some View {
        switch section {
        case .speed:
            VStack(alignment: .leading, spacing: 2) {
                DeskSliderRow(
                    label: String(localized: "Speed", table: VideoStudioCopy.table, comment: "Video Studio clip panel: label of the playback-rate chips"),
                    value: clip.speed, range: VideoClip.speedRange,
                    valueText: clip.speed.formatted(.number.precision(.significantDigits(1...3))) + "×",
                    anchor: VideoClip.speedRange.lowerBound,
                    model: model,
                    set: { model.setSpeed(($0 * 20).rounded() / 20, for: clip.id) },
                    reset: { model.pushUndo(); model.setSpeed(1, for: clip.id) }
                )
                DeskSpeedPresets(speed: clip.speed) { speed in
                    guard abs(clip.speed - speed) > 0.001 else { return }
                    model.pushUndo()
                    model.setSpeed(speed, for: clip.id)
                }
                .padding(.leading, DeskRowMetrics.labelWidth)
            }
            .padding(.horizontal, deskInset)
            .padding(.top, firstRowTop)
        case .volume:
            DeskVolumeRow(
                isMuted: clip.isMuted, volume: clip.volume, model: model,
                toggleMute: { model.toggleClipMuted(clip.id) },
                set: { model.setClipVolume($0, for: clip.id) },
                reset: { model.pushUndo(); model.setClipVolume(1, for: clip.id) }
            )
            .padding(.leading, deskInset - DeskRowMetrics.muteGap)
            .padding(.trailing, deskInset)
            .padding(.top, AppTheme.Spacing.xs)
        case .duration:
            if model.snapGrid != nil {
                durationSlider(clip)
                    .padding(.top, firstRowTop)
            } else {
                DeskSliderRow(
                    label: String(localized: "Duration", table: VideoStudioCopy.table, comment: "Video Studio clip panel: how long a still stays on screen"),
                    value: clip.photoDuration, range: VideoClip.photoDurationRange,
                    valueText: String(format: "%.1fs", clip.photoDuration),
                    model: model,
                    set: { model.setPhotoDuration($0, for: clip.id) },
                    reset: { model.pushUndo(); model.setPhotoDuration(VideoClip.defaultPhotoDuration, for: clip.id) }
                )
                .padding(.horizontal, deskInset)
                .padding(.top, firstRowTop)
            }
        case .fade:
            deskHeader(Text("Fade", tableName: VideoStudioCopy.table, comment: "Video Studio clip panel: header over the clip's fade in and fade out"))
            DeskSliderRow(
                label: String(localized: "Fade in", table: VideoStudioCopy.table, comment: "Video Studio iPad clip panel: the fade-in slider"),
                value: clip.fadeIn, range: 0...max(0.1, clip.maximumFade()),
                valueText: String(format: "%.1fs", clip.fadeIn), model: model,
                set: { model.setFade($0, at: .start, for: clip.id) },
                reset: { model.pushUndo(); model.setFade(0, at: .start, for: clip.id) }
            )
            .padding(.horizontal, deskInset)
            .padding(.top, layout == .dock ? 2 : 0)
            DeskSliderRow(
                label: String(localized: "Fade out", table: VideoStudioCopy.table, comment: "Video Studio iPad clip panel: the fade-out slider"),
                value: clip.fadeOut, range: 0...max(0.1, clip.maximumFade()),
                valueText: String(format: "%.1fs", clip.fadeOut), model: model,
                set: { model.setFade($0, at: .end, for: clip.id) },
                reset: { model.pushUndo(); model.setFade(0, at: .end, for: clip.id) }
            )
            .padding(.horizontal, deskInset)
        case .motion:
            deskHeader(Text("Motion", tableName: VideoStudioCopy.table, comment: "Video Studio clip panel: header over the clip's motion effects — zoom, pan, shake"))
            VideoPopUpButton(
                title: VideoStudioCopy.motion,
                options: VideoClipPanelSections.motionOptions,
                selected: clip.effect,
                name: \.displayName
            ) { effect in
                guard effect != clip.effect else { return }
                model.setEffect(effect, for: clip.id)
            }
            .padding(.horizontal, deskInset)
            .padding(.top, layout == .dock ? 4 : 2)
        }
    }

    /// The first row's top: 3 under the inspector's divider, flush with a
    /// dock column's top (y 1129, board IP2).
    private var firstRowTop: CGFloat {
        layout == .dock ? 0 : DeskRowMetrics.firstRowTop
    }

    /// "Fade", "Motion": 15pt semibold, 28 tall and 8 under the row above;
    /// in the dock 24 tall at the top of its own column (y 1129, board IP2).
    private func deskHeader(_ text: Text) -> some View {
        text
            .font(EditorTheme.font(size: DeskRowMetrics.headerSize, weight: .semibold))
            .foregroundStyle(.white)
            .frame(height: layout == .dock ? 24 : DeskRowMetrics.headerHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, deskInset)
            .padding(.top, layout == .dock ? 0 : 8)
    }

    @ViewBuilder
    private func phoneClipSection(_ section: VideoClipPanelSection, _ clip: VideoClip) -> some View {
        switch section {
        case .speed:
            speedChips(clip)
        case .volume:
            // This clip's level, not the project's: Video sound is the
            // Music panel's (FS-12.08 §2). Its speaker mutes it.
            MutableVolumeRow(
                isMuted: clip.isMuted, volume: clip.volume, model: model,
                toggleMute: { model.toggleClipMuted(clip.id) },
                set: { model.setClipVolume($0, for: clip.id) },
                reset: { model.pushUndo(); model.setClipVolume(1, for: clip.id) }
            )
        case .duration:
            durationSlider(clip)
        case .fade:
            sectionHeader(Text("Fade", tableName: VideoStudioCopy.table, comment: "Video Studio clip panel: header over the clip's fade in and fade out"))
            InspectorSlider(
                label: "In", value: clip.fadeIn, range: 0...max(0.1, clip.maximumFade()),
                valueText: String(format: "%.1fs", clip.fadeIn),
                accessibilityName: String(localized: "Fade in", table: VideoStudioCopy.table, comment: "Video Studio iPad clip panel: the fade-in slider"),
                model: model,
                set: { model.setFade($0, at: .start, for: clip.id) },
                reset: { model.pushUndo(); model.setFade(0, at: .start, for: clip.id) }
            )
            InspectorSlider(
                label: "Out", value: clip.fadeOut, range: 0...max(0.1, clip.maximumFade()),
                valueText: String(format: "%.1fs", clip.fadeOut),
                accessibilityName: String(localized: "Fade out", table: VideoStudioCopy.table, comment: "Video Studio iPad clip panel: the fade-out slider"),
                model: model,
                set: { model.setFade($0, at: .end, for: clip.id) },
                reset: { model.pushUndo(); model.setFade(0, at: .end, for: clip.id) }
            )
        case .motion:
            if isDesk {
                sectionHeader(Text("Motion", tableName: VideoStudioCopy.table, comment: "Video Studio clip panel: header over the clip's motion effects — zoom, pan, shake"))
                VideoPopUpButton(
                    title: VideoStudioCopy.motion,
                    options: VideoClipPanelSections.motionOptions,
                    selected: clip.effect,
                    name: \.displayName
                ) { effect in
                    guard effect != clip.effect else { return }
                    model.setEffect(effect, for: clip.id)
                }
                .padding(.horizontal, deskInset)
            } else {
                ClipEffectRow(selected: clip.effect) { effect in
                    guard effect != clip.effect else { return }
                    model.setEffect(effect, for: clip.id)
                }
                .padding(.top, 4)
            }
        }
    }

    /// Trim's block (FS-12.04b §4, FS-12.05 §3): Start to Playhead · End to
    /// Playhead, and how else a clip is cut.
    private func trimBlock(_ clip: VideoClip) -> some View {
        // With the playhead outside the clip, or on its edge, there is
        // nothing to cut: the chips dim and say where the playhead must go
        // (FS-12.05 AC-7) rather than doing nothing on a tap.
        let isAvailable = model.trimChipsUnavailable == nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                trimChip(VideoStudioCopy.startToPlayhead, systemImage: "arrow.left.to.line", isEnabled: isAvailable) {
                    trim(.start)
                }
                trimChip(VideoStudioCopy.endToPlayhead, systemImage: "arrow.right.to.line", isEnabled: isAvailable) {
                    trim(.end)
                }
            }
            Text(isAvailable ? VideoStudioCopy.dragEdgesHint : VideoStudioCopy.movePlayheadIntoClip)
                .font(EditorTheme.font(size: 11))
                .foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, AppTheme.Size.toolPanelMargin)
        .padding(.vertical, AppTheme.Spacing.xs)
    }

    /// One chip's cut. What would be left under a clip's minimum does
    /// nothing, and says so with the error haptic.
    private func trim(_ end: VideoStudioModel.ClipEnd) {
        if model.trimSelectedClipToPlayhead(end) == .tooShort {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func trimChip(_ title: String, systemImage: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage).font(EditorTheme.font(size: 12, weight: .semibold))
                Text(title).font(EditorTheme.font(size: 12, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.28))
            .frame(maxWidth: .infinity)
            .frame(height: VideoStudioMetrics.trimChipHeight)
            .background(
                RoundedRectangle(cornerRadius: VideoStudioMetrics.trimChipRadius, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    @ViewBuilder
    private func sectionHeader(_ text: Text) -> some View {
        if isDesk {
            // Title Case, as the iPad's inspector writes its sections.
            text
                .font(EditorTheme.font(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(height: VideoStudioMetrics.deskSectionTitleHeight)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, deskInset)
                .padding(.top, 8)
        } else {
            text
                .toolCaps()
                .padding(.horizontal, AppTheme.Size.toolPanelMargin)
                .padding(.top, AppTheme.Spacing.xs)
        }
    }

    /// Controls' inset in the iPad's inspector (17 from the column's edge,
    /// past its hairline) and in the dock's columns (their own edge).
    private var deskInset: CGFloat { layout == .dock ? 0 : 16 }

    /// 0.5× · 1× · 2× · 4× — the speeds a cut is usually after, one tap each.
    private func speedChips(_ clip: VideoClip) -> some View {
        HStack(spacing: 6) {
            Text("Speed", tableName: VideoStudioCopy.table, comment: "Video Studio clip panel: label of the playback-rate chips")
                .font(EditorTheme.font(size: 12))
                .foregroundStyle(theme.tools.dimText)
                .frame(width: 64, alignment: .leading)
                // Each chip says "… speed" itself.
                .accessibilityHidden(true)
            ForEach(VideoClipPanelSections.speedPresets, id: \.self) { speed in
                let isOn = abs(clip.speed - speed) < 0.001
                Button {
                    guard !isOn else { return }
                    model.pushUndo()
                    model.setSpeed(speed, for: clip.id)
                } label: {
                    Text(speed.formatted(.number.precision(.significantDigits(1...2))) + "×")
                        .font(EditorTheme.font(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isOn ? Color.black : Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: VideoStudioMetrics.speedChipHeight)
                        .background(Capsule().fill(isOn ? Color.white : Color.white.opacity(0.06)))
                        // Drawn 30, touched 44 (the Duo's chips are 37 wide):
                        // the shape grows into the row's padding and the gaps
                        // and is padded back, so nothing moves.
                        .padding(Self.speedChipGrowth)
                        .contentShape(Rectangle())
                        .padding(Self.negated(Self.speedChipGrowth))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VideoStudioCopy.speedPresetName(speed))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, AppTheme.Size.toolPanelMargin)
        .padding(.vertical, 4)
        // Its chips' touch reaches 2pt into the row below: drawn above it.
        .zIndex(1)
    }

    private static var speedChipGrowth: EdgeInsets {
        let growth = VideoStudioMetrics.speedChipTouchGrowth
        return EdgeInsets(top: growth.top, leading: growth.side, bottom: growth.bottom, trailing: growth.side)
    }

    private static func negated(_ insets: EdgeInsets) -> EdgeInsets {
        EdgeInsets(top: -insets.top, leading: -insets.leading, bottom: -insets.bottom, trailing: -insets.trailing)
    }

    /// How long a still stays on screen, 0.5–10 s. Stills only: a video's
    /// length is cut at its edges.
    @ViewBuilder
    private func durationSlider(_ clip: VideoClip) -> some View {
        if let grid = model.snapGrid,
           let index = model.recipe.clips.firstIndex(where: { $0.id == clip.id }),
           index < model.clipPlacements.count {
            // Snapping to a bed's beats (FS-12.12 §5): the still's end
            // sticks to them.
            VideoBeatSlider(model: model, clip: clip, clipStart: model.clipPlacements[index].start, grid: grid, isDesk: isDesk)
        } else {
            plainDurationSlider(clip)
        }
    }

    private func plainDurationSlider(_ clip: VideoClip) -> some View {
        InspectorSlider(
            label: "Duration", value: clip.photoDuration, range: VideoClip.photoDurationRange,
            valueText: String(format: "%.1fs", clip.photoDuration), model: model,
            set: { model.setPhotoDuration($0, for: clip.id) },
            reset: { model.pushUndo(); model.setPhotoDuration(VideoClip.defaultPhotoDuration, for: clip.id) }
        )
    }

    /// A multi-select group's controls (FS-12.11 §5), under its row.
    @ViewBuilder
    private var groupParams: some View {
        ScrollView(showsIndicators: false) {
            VideoGroupPanel(model: model, isDesk: isDesk, showsLookTiles: layout != .band)
        }
    }

    @ViewBuilder
    private var textParams: some View {
        if isDesk, let overlay = model.selectedOverlay, overlay.kind == .text {
            // The iPad shows a caption's every section at once (FS-12.04b §4).
            VideoDeskTextPanel(model: model, overlay: overlay, actions: actions, isDock: layout == .dock)
        } else if let overlay = model.selectedOverlay {
            switch model.inspectorTextTool {
            case .edit: transformParams(overlay, editsText: true)
            case .transform: transformParams(overlay)
            case .font: fontParams(overlay)
            case .color: colorParams(overlay)
            case .align: alignParams(overlay)
            case .style: styleParams(overlay)
            case .animate: animateParams(overlay)
            }
        }
    }

    @ViewBuilder
    private func transformParams(_ overlay: PhotoOverlay, editsText: Bool = false) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                // Content first: editing the words is the commonest reason to
                // open a caption, so it never hides behind a command.
                if overlay.kind == .text {
                    OverlayTextField(
                        model: model, overlay: overlay,
                        onExpand: { actions.onEditText(overlay) },
                        focusesOnAppear: editsText
                    )
                }
                InspectorSlider(
                    label: "Size", value: overlay.size, range: 0.02...0.4,
                    valueText: String(format: "%.0f", overlay.size * 1000), model: model,
                    set: { newValue in model.updateSelectedOverlay { $0.size = newValue } },
                    reset: { model.pushUndo(); model.updateSelectedOverlay { $0.size = overlay.kind == .image ? 0.25 : 0.05 } }
                )
                InspectorSlider(
                    label: "Opacity", value: overlay.opacity, range: 0...1,
                    valueText: "\(Int(overlay.opacity * 100))", model: model,
                    set: { newValue in model.updateSelectedOverlay { $0.opacity = newValue } },
                    reset: { model.pushUndo(); model.updateSelectedOverlay { $0.opacity = 1 } }
                )
                startsAtSlider(overlay)
            }
        }
    }

    /// Typeface plus the two weights that belong with it — Bold and Italic are
    /// font choices, not standalone commands. (The iPad's caption panel,
    /// every section at once, is `VideoDeskTextPanel`.)
    private func fontParams(_ overlay: PhotoOverlay) -> some View {
        phoneFontParams(overlay)
    }

    private func phoneFontParams(_ overlay: PhotoOverlay) -> some View {
        VStack(spacing: 10) {
            Button(action: actions.onPickFont) {
                HStack(spacing: 8) {
                    Image(systemName: "textformat.alt").font(EditorTheme.font(size: 14, weight: .medium))
                    Text(overlay.fontFamilyName.isEmpty ? String(localized: "System") : overlay.fontFamilyName)
                        .font(EditorTheme.font(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    DisclosureChevron(.tool)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .contentShape(Rectangle().inset(by: VideoStudioMetrics.fontButtonHitInset))
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                fontToggle("Bold", "bold", isOn: overlay.isBold) {
                    model.pushUndo(); model.updateSelectedOverlay { $0.isBold.toggle() }
                }
                fontToggle("Italic", "italic", isOn: overlay.isItalic) {
                    model.pushUndo(); model.updateSelectedOverlay { $0.isItalic.toggle() }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppTheme.Size.toolPanelMargin)
        .padding(.top, AppTheme.Spacing.xs)
    }

    private func fontToggle(
        _ title: LocalizedStringKey,
        _ systemImage: String,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage).font(EditorTheme.font(size: 14, weight: .medium))
                Text(title).font(EditorTheme.font(size: 12.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .videoChoiceTile(isSelected: isOn)
            .contentShape(Rectangle().inset(by: VideoStudioMetrics.fontToggleHitInset))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Fill colour swatches + opacity. No system `ColorPicker` (the app builds
    /// colour UI by hand everywhere), and no custom wheel — the compact sheet keeps
    /// to the swatches a caption is nearly always one of.
    private func colorParams(_ overlay: PhotoOverlay) -> some View {
        VStack(spacing: 0) {
            OverlaySwatchRow(model: model, selected: overlay.fill) { color in
                model.updateSelectedOverlay { $0.fill = color }
            }
            InspectorSlider(
                label: "Opacity", value: overlay.opacity, range: 0...1,
                valueText: "\(Int(overlay.opacity * 100))", model: model,
                set: { newValue in model.updateSelectedOverlay { $0.opacity = newValue } },
                reset: { model.pushUndo(); model.updateSelectedOverlay { $0.opacity = 1 } }
            )
            Spacer(minLength: 0)
        }
    }

    private func alignParams(_ overlay: PhotoOverlay) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                OverlayAlignmentRow(model: model, selected: overlay.alignment)
                InspectorSlider(
                    label: "Tracking", value: overlay.tracking, range: -0.1...0.4,
                    valueText: String(format: "%+.0f", overlay.tracking * 100),
                    anchor: 0, notch: true, detent: 0, model: model,
                    set: { newValue in model.updateSelectedOverlay { $0.tracking = newValue } },
                    reset: { model.pushUndo(); model.updateSelectedOverlay { $0.tracking = 0 } }
                )
                InspectorSlider(
                    label: "Line spacing", value: overlay.lineSpacing, range: 0...0.6,
                    valueText: String(format: "%.0f", overlay.lineSpacing * 100), model: model,
                    set: { newValue in model.updateSelectedOverlay { $0.lineSpacing = newValue } },
                    reset: { model.pushUndo(); model.updateSelectedOverlay { $0.lineSpacing = 0.15 } }
                )
            }
        }
    }

    /// Outline thickness + colour and a drop shadow — the two ways to lift a
    /// caption off a busy frame.
    private func styleParams(_ overlay: PhotoOverlay) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                InspectorSlider(
                    label: "Outline", value: overlay.outlineWidth, range: 0...0.15,
                    valueText: String(format: "%.0f", overlay.outlineWidth * 100), model: model,
                    set: { newValue in model.updateSelectedOverlay { $0.outlineWidth = newValue } },
                    reset: { model.pushUndo(); model.updateSelectedOverlay { $0.outlineWidth = 0 } }
                )
                if overlay.outlineWidth > 0.0005 {
                    OverlaySwatchRow(model: model, selected: overlay.outlineColor) { color in
                        model.updateSelectedOverlay { $0.outlineColor = color }
                    }
                }
                InspectorSlider(
                    label: "Shadow", value: overlay.shadowOpacity, range: 0...1,
                    valueText: "\(Int(overlay.shadowOpacity * 100))", model: model,
                    set: { newValue in
                        model.updateSelectedOverlay {
                            $0.shadowOpacity = newValue
                            // A shadow with zero blur and zero offset is invisible;
                            // seed sensible geometry the first time it is turned up.
                            if newValue > 0.001, $0.shadowRadius == 0, $0.shadowOffsetY == 0 {
                                $0.shadowRadius = 0.06
                                $0.shadowOffsetY = 0.03
                            }
                        }
                    },
                    reset: { model.pushUndo(); model.updateSelectedOverlay { $0.shadowOpacity = 0 } }
                )
                if overlay.shadowOpacity > 0.001 {
                    InspectorSlider(
                        label: "Blur", value: overlay.shadowRadius, range: 0...0.2,
                        valueText: String(format: "%.0f", overlay.shadowRadius * 100), model: model,
                        set: { newValue in model.updateSelectedOverlay { $0.shadowRadius = newValue } },
                        reset: { model.pushUndo(); model.updateSelectedOverlay { $0.shadowRadius = 0.06 } }
                    )
                }
            }
        }
    }

    /// In / out animation choosers plus their ramp-length sliders.
    @ViewBuilder
    private func animateParams(_ overlay: PhotoOverlay) -> some View {
        let timed = model.selectedTimedOverlay
        ScrollView(showsIndicators: false) {
            VStack(spacing: 6) {
                if isDesk {
                    // Two pop-ups side by side (IL3, IP3): Animate In ·
                    // Animate Out.
                    HStack(spacing: 8) {
                        VideoPopUpButton(
                            title: VideoStudioCopy.animateIn,
                            options: OverlayAnimation.allCases,
                            selected: timed?.animateIn ?? .none,
                            name: \.displayName
                        ) { kind in
                            model.pushUndo()
                            model.updateSelectedTimedOverlay { $0.animateIn = kind }
                        }
                        VideoPopUpButton(
                            title: VideoStudioCopy.animateOut,
                            options: OverlayAnimation.allCases,
                            selected: timed?.animateOut ?? .none,
                            name: \.displayName
                        ) { kind in
                            model.pushUndo()
                            model.updateSelectedTimedOverlay { $0.animateOut = kind }
                        }
                    }
                    .padding(.horizontal, deskInset)
                } else {
                OverlayAnimationRow(
                    title: "In",
                    selected: timed?.animateIn ?? .none
                ) { kind in
                    model.pushUndo()
                    model.updateSelectedTimedOverlay { $0.animateIn = kind }
                }
                }
                if (timed?.animateIn ?? .none) != .none {
                    InspectorSlider(
                        label: "In time", value: timed?.inDuration ?? 0.4, range: 0.1...2,
                        valueText: String(format: "%.1fs", timed?.inDuration ?? 0.4), model: model,
                        set: { newValue in model.updateSelectedTimedOverlay { $0.inDuration = newValue } },
                        reset: { model.pushUndo(); model.updateSelectedTimedOverlay { $0.inDuration = 0.4 } }
                    )
                }
                if !isDesk {
                    OverlayAnimationRow(
                        title: "Out",
                        selected: timed?.animateOut ?? .none
                    ) { kind in
                        model.pushUndo()
                        model.updateSelectedTimedOverlay { $0.animateOut = kind }
                    }
                }
                if (timed?.animateOut ?? .none) != .none {
                    InspectorSlider(
                        label: "Out time", value: timed?.outDuration ?? 0.4, range: 0.1...2,
                        valueText: String(format: "%.1fs", timed?.outDuration ?? 0.4), model: model,
                        set: { newValue in model.updateSelectedTimedOverlay { $0.outDuration = newValue } },
                        reset: { model.pushUndo(); model.updateSelectedTimedOverlay { $0.outDuration = 0.4 } }
                    )
                }
            }
            .padding(.top, 4)
        }
    }

    private func startsAtSlider(_ overlay: PhotoOverlay) -> some View {
        let timed = model.selectedTimedOverlay
        let start = timed?.start ?? 0
        return InspectorSlider(
            label: "Starts at", value: start, range: 0...max(0.1, model.totalDuration),
            valueText: String(format: "%.1fs", start), model: model,
            set: { newValue in model.setOverlayTiming(start: newValue, duration: timed?.duration, forOverlay: overlay.id) },
            reset: { model.pushUndo(); model.setOverlayTiming(start: 0, duration: timed?.duration, forOverlay: overlay.id) }
        )
    }

    @ViewBuilder
    private var musicParams: some View {
        if let music = model.selectedMusicTrack, model.activeItemCommand == .beats {
            ScrollView(showsIndicators: false) {
                VideoBeatsPanel(model: model, music: music, isDesk: isDesk, previewsInline: layout != .band)
            }
        } else if let music = model.selectedMusicTrack, model.activeItemCommand == .ducking {
            ScrollView(showsIndicators: false) {
                VideoDuckingPanel(model: model, music: music, isDesk: isDesk, isColumn: layout == .column && !isDesk)
            }
        } else if let music = model.selectedMusicTrack {
            VStack(spacing: 0) {
                MutableVolumeRow(
                    isMuted: music.isMuted, volume: music.volume, model: model,
                    toggleMute: { model.toggleMusicMuted(music.id) },
                    set: { model.setMusicVolume($0, for: music.id) },
                    reset: { model.pushUndo(); model.setMusicVolume(1, for: music.id) }
                )
                InspectorSlider(
                    label: "Fade in", value: music.fadeIn, range: MusicTrack.fadeRange,
                    valueText: String(format: "%.1fs", music.fadeIn), model: model,
                    set: { model.setMusicFadeIn($0, for: music.id) },
                    reset: { model.pushUndo(); model.setMusicFadeIn(2, for: music.id) }
                )
                InspectorSlider(
                    label: "Fade out", value: music.fadeOut, range: MusicTrack.fadeRange,
                    valueText: String(format: "%.1fs", music.fadeOut), model: model,
                    set: { model.setMusicFadeOut($0, for: music.id) },
                    reset: { model.pushUndo(); model.setMusicFadeOut(2, for: music.id) }
                )
            }
        }
    }

    @ViewBuilder
    private var globalParams: some View {
        switch model.activeToolPanel {
        // No panel open and nothing selected: the inspector has nothing to
        // say, and the screen does not draw it at all.
        case .none:
            EmptyView()
        case .look, .music, .media, .videoSettings, .export, .text:
            // Drawn by their own panels in place of the whole band.
            EmptyView()
        }
    }

}
