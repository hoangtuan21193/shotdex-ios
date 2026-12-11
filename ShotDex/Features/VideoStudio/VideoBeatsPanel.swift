import SwiftUI
import UIKit

/// A music bed's Beats (FS-12.12 §3, board F2_P_BeatDetect): the beat card
/// — what the analysis found, or that it is finding — then Snap, SNAP TO,
/// Offset and Cut Clips to Beat.
struct VideoBeatsPanel: View {
    @Environment(\.theme) private var theme
    @Bindable var model: VideoStudioModel
    let music: MusicTrack
    var isDesk = false
    /// A column — the iPad's inspector, the Duo's 264 — draws the Cut to
    /// Beat preview in place; the phone and the cover open it from a
    /// button (§6).
    var previewsInline = false
    /// The section the iPad's clip inspector carries while a bed snaps
    /// (board F2_IL_BeatSnap): "Beats · A1 Morning Drive", what was found,
    /// Snap, Snap To and Offset — no Cut to Beat, that is the bed's.
    var isClipSection = false
    @Environment(\.videoStudioWindowClass) private var windowClass

    /// The Duo cover (board F2_DC_Beats): the card names the track, no
    /// SNAP TO header, the button and a short line first — Offset is
    /// scrolled to under them (§3).
    private var isCover: Bool { windowClass == .duoCover }
    private var inset: CGFloat { isCover ? 14 : 16 }

    var body: some View {
        // The cover's rows sit closer: the card, Snap and the chips with
        // no gap, 8 to the button (F2_DC_Beats).
        VStack(alignment: .leading, spacing: isCover ? 0 : 8) {
            if isClipSection {
                Text(verbatim: VideoStudioCopy.beats + " · " + model.laneName(for: music) + " " + music.displayName)
                    .font(EditorTheme.font(.headline, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(height: 28)
                    .padding(.horizontal, inset)
                foundLine
            } else if let preview = model.cutToBeatPreview, isNarrowColumn {
                // The Duo's 264 column (board F2_DI_CutToBeat): the preview
                // first, then Snap and Offset, Apply last — no card, no
                // SNAP TO; the column has no height for them.
                cutToBeatPreview(preview, appliesAtEnd: true)
            } else {
                beatCard
                    .padding(.bottom, isCover ? 3 : 0)
            }
            snapRow
            if !(isNarrowColumn && model.cutToBeatPreview != nil) { snapToRow }
            if isCover {
                cutToBeatSection
                    .padding(.top, 8)
                offsetRow
                    .padding(.top, 8)
            } else {
                offsetRow
            }
            if !isClipSection, !isCover {
                if isNarrowColumn, let preview = model.cutToBeatPreview {
                    applyButton(preview)
                        .padding(.horizontal, inset)
                } else {
                    cutToBeatSection
                }
            }
        }
        .onAppear { if previewsInline { model.beginCutToBeatPreview() } }
        .onChange(of: model.beatState(for: music)) { if previewsInline { model.beginCutToBeatPreview() } }
        .padding(.top, isCover ? 0 : 4)
        .padding(.bottom, 8)
    }

    // MARK: Snap

    /// "Snap clips to beats" — dimmed 0.28 with no steady beat to snap to
    /// (AC-3); turning it on turns every other bed's off (§5).
    private var snapRow: some View {
        let canSnap = model.canSnap(to: music)
        return Toggle(isOn: Binding(
            get: { music.beatSnap.isOn },
            set: { model.setBeatSnap($0, for: music.id) }
        )) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.right.to.line")
                    .font(EditorTheme.font(.body, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Text(isDesk || previewsInline ? VideoStudioCopy.snapToBeats : VideoStudioCopy.snapClipsToBeats)
                    .font(EditorTheme.font(isDesk ? .headline : .callout))
                    .foregroundStyle(.white)
            }
        }
        .modifier(VideoSwitchStyle(isDesk: isDesk))
        .padding(.horizontal, inset)
        .frame(height: isDesk ? 44 : isCover ? 40 : 42)
        .disabled(!canSnap && !music.beatSnap.isOn)
        .opacity(canSnap || music.beatSnap.isOn ? 1 : 0.28)
    }

    /// SNAP TO: Every Beat · Every Bar (§5) — two 30pt segments under a
    /// header on the phone; on the iPad one 328×36 segmented control whose
    /// name only VoiceOver reads (board F2_IL_BeatSnap).
    @ViewBuilder
    private var snapToRow: some View {
        let canSnap = model.canSnap(to: music)
        if isDesk {
            VideoDeskSegmented(
                items: BeatGrid.Division.allCases.map { division in
                    (division, division == .beat ? VideoStudioCopy.everyBeat : VideoStudioCopy.everyBar, "beatDivision.\(division)")
                },
                selection: Binding(
                    get: { music.beatSnap.division },
                    set: { model.setBeatDivision($0, for: music.id) }
                ),
                label: Text(snapToTitle)
            )
            .padding(.horizontal, inset)
            .disabled(!canSnap)
            .opacity(canSnap ? 1 : 0.28)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if !isCover {
                    Text(snapToTitle)
                        .toolCaps()
                }
                HStack(spacing: isCover ? 8 : 4) {
                    ForEach(BeatGrid.Division.allCases, id: \.self) { division in
                        let isOn = music.beatSnap.division == division
                        Button { model.setBeatDivision(division, for: music.id) } label: {
                            Text(division == .beat ? VideoStudioCopy.everyBeat : VideoStudioCopy.everyBar)
                                .font(EditorTheme.font(.body, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: isCover ? 28 : 30)
                                .background(
                                    RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                                        .fill(isOn ? theme.tools.chipSelected : theme.tools.chipIdle)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            .padding(.horizontal, inset)
            .disabled(!canSnap)
            .opacity(canSnap ? 1 : 0.28)
        }
    }

    private var snapToTitle: String {
        String(localized: "Snap To", table: VideoStudioCopy.table, comment: "Video Studio beats: header over Every Beat and Every Bar")
    }

    /// Offset −250…+250 ms, a notch at 0 (§5): the grid moves under a
    /// beat that was found a hair early or late.
    @ViewBuilder
    private var offsetRow: some View {
        let canSnap = model.canSnap(to: music)
        let label = String(localized: "Offset", table: VideoStudioCopy.table, comment: "Video Studio beats: shifts every beat of the bed a few milliseconds earlier or later")
        let range = Double(MusicBeatSnap.offsetRange.lowerBound)...Double(MusicBeatSnap.offsetRange.upperBound)
        // The track is the beat colour, with a white trail from 0 rather
        // than the plain fill the other studio sliders draw (AC-16).
        let beatColor = DataColors.timelineBeat.opacity(0.35)
        Group {
            if isDesk {
                // The iPad's Mac-style row, 44 tall (F2_IL_BeatSnap).
                DeskSliderRow(
                    label: label, value: Double(music.beatSnap.offsetMs), range: range,
                    valueText: VideoStudioCopy.offsetMilliseconds(music.beatSnap.offsetMs),
                    anchor: 0, trackColor: beatColor, showsAnchorNotch: true, detent: 0, model: model,
                    set: { model.setBeatOffset(Int($0.rounded()), for: music.id) },
                    reset: { model.pushUndo(); model.setBeatOffset(0, for: music.id) }
                )
                .padding(.horizontal, inset)
            } else {
                EditorValueSlider(
                    label: label,
                    value: Double(music.beatSnap.offsetMs),
                    range: range,
                    valueText: VideoStudioCopy.offsetMilliseconds(music.beatSnap.offsetMs),
                    anchor: 0, showsAnchorNotch: true, detent: 0,
                    trackGradient: LinearGradient(colors: [beatColor, beatColor], startPoint: .leading, endPoint: .trailing),
                    showsTrailOverGradient: true,
                    onBeginDrag: { model.beginUndoGroup() },
                    onDrag: { model.setBeatOffset(Int($0.rounded()), for: music.id) },
                    onEndDrag: { _, _, _ in model.endUndoGroup() },
                    onReset: { model.pushUndo(); model.setBeatOffset(0, for: music.id) }
                )
            }
        }
        .disabled(!canSnap)
        .opacity(canSnap ? 1 : 0.28)
    }

    /// "96 BPM · 4/4 detected" — the clip section's one line about the bed.
    @ViewBuilder
    private var foundLine: some View {
        if case .found(let analysis) = model.beatState(for: music) {
            HStack(spacing: 10) {
                Image(systemName: VideoItemCommand.beats.systemImage)
                    .font(EditorTheme.font(.subhead, weight: .semibold))
                    .foregroundStyle(DataColors.timelineBeat)
                    .frame(width: 22)
                Text(VideoStudioCopy.bpmLine(analysis.bpm))
                    .font(EditorTheme.font(.headline))
                    .foregroundStyle(.white)
                Text(VideoStudioCopy.detected)
                    .font(EditorTheme.font(.subhead))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer(minLength: 0)
            }
            .frame(height: AppTheme.Size.minTouch)
            .padding(.horizontal, inset)
        }
    }

    // MARK: Cut to Beat

    /// The Duo's inner column: inline, but without the iPad's height.
    private var isNarrowColumn: Bool { previewsInline && !isDesk && !isClipSection }

    @ViewBuilder
    private var cutToBeatSection: some View {
        let canSnap = model.canSnap(to: music)
        Group {
            if let preview = model.cutToBeatPreview {
                cutToBeatPreview(preview)
            } else if !previewsInline {
                VStack(alignment: .leading, spacing: isCover ? 2 : 6) {
                    Button { model.beginCutToBeatPreview() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "scissors")
                                .font(EditorTheme.font(.subhead, weight: .semibold))
                            Text(VideoStudioCopy.cutClipsToBeat)
                                .font(EditorTheme.font(.subhead, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: isCover ? 40 : 44)
                        .background(
                            RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let footnote = cutToBeatFootnote(canSnap: canSnap) {
                        Text(footnote)
                            .font(EditorTheme.font(.caption))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
                .padding(.horizontal, inset)
            }
        }
        .disabled(!canSnap)
        .opacity(canSnap ? 1 : 0.28)
    }

    /// What the button does — or, dimmed while beats are found, why it is
    /// (FS-12.19 A7). No steady beat or an unreadable track: the card above
    /// already says so, and once is enough.
    private func cutToBeatFootnote(canSnap: Bool) -> String? {
        if canSnap { return isCover ? VideoStudioCopy.cutToBeatExplainerShort : VideoStudioCopy.cutToBeatExplainer }
        switch model.beatState(for: music) {
        case .finding, nil: return VideoStudioCopy.cutToBeatWaitsForBeats
        default: return nil
        }
    }

    /// The preview (§6, board F2_DI_CutToBeat): CUT TO BEAT, the spacing
    /// chips, "4 cuts move · largest +0.8s", what reaches how, and Apply.
    private func cutToBeatPreview(_ preview: CutToBeatMath.Preview, appliesAtEnd: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if isDesk {
                Text(VideoStudioCopy.cutToBeat)
                    .font(EditorTheme.font(.headline, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text(VideoStudioCopy.cutToBeat).toolCaps()
            }
            HStack(spacing: 4) {
                ForEach(CutToBeatMath.Spacing.allCases, id: \.self) { spacing in
                    let isOn = model.cutToBeatSpacing == spacing
                    Button { model.cutToBeatSpacing = spacing } label: {
                        Text(VideoStudioCopy.spacingTitle(spacing))
                            .font(EditorTheme.font(isDesk ? .subhead : .footnote, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: isDesk ? 32 : 28)
                            .background(
                                RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
                                    .fill(isOn ? theme.tools.chipSelected : theme.tools.chipIdle)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Label {
                Text(preview.movingCount == 0 && preview.cannotMoveCount == 0
                     ? VideoStudioCopy.cutsAlreadyOnBeat
                     : VideoStudioCopy.cutsMove(preview.movingCount, largest: preview.largestShift, cannotMove: preview.cannotMoveCount))
                    .font(EditorTheme.font(isDesk ? .subhead : .body, weight: .semibold))
                    .foregroundStyle(.white)
            } icon: {
                Image(systemName: VideoItemCommand.beats.systemImage)
                    .foregroundStyle(DataColors.timelineBeat)
            }
            Label {
                Text(VideoStudioCopy.photosStretchVideosTrim)
                    .font(EditorTheme.font(isDesk ? .body : .caption))
                    .foregroundStyle(.white.opacity(0.45))
            } icon: {
                Image(systemName: "film")
                    .foregroundStyle(.white.opacity(0.45))
            }
            if !appliesAtEnd { applyButton(preview) }
        }
        .padding(.horizontal, inset)
    }

    private func applyButton(_ preview: CutToBeatMath.Preview) -> some View {
        Button { model.applyCutToBeat() } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(EditorTheme.font(.callout, weight: .bold))
                Text(VideoStudioCopy.applyToClips(preview.clipCount))
                    .font(EditorTheme.font(.subhead, weight: .semibold))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: isDesk ? 44 : 40)
            .background(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous).fill(Color.white))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(preview.movingCount == 0)
        .opacity(preview.movingCount == 0 ? 0.28 : 1)
    }

    // MARK: Card

    private var beatCard: some View {
        let state = model.beatState(for: music)
        return HStack(spacing: 12) {
            ZStack {
                Circle().fill(DataColors.timelineBeat.opacity(0.16))
                if state == .finding || state == nil {
                    ProgressView()
                        .controlSize(.small)
                        .tint(DataColors.timelineBeat)
                } else {
                    Image(systemName: VideoItemCommand.beats.systemImage)
                        .font(EditorTheme.font(.subhead, weight: .semibold))
                        .foregroundStyle(DataColors.timelineBeat)
                }
            }
            .frame(width: VideoStudioMetrics.beatCardDisc, height: VideoStudioMetrics.beatCardDisc)
            VStack(alignment: .leading, spacing: 2) {
                Text(cardTitle(state))
                    .font(EditorTheme.font(isDesk ? .headline : .subhead, weight: .semibold))
                    .foregroundStyle(.white)
                if let detail = cardDetail(state) {
                    Text(detail)
                        .font(EditorTheme.font(isDesk ? .body : .caption))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: VideoStudioMetrics.beatCardHeight)
        .background(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous).fill(Color.white.opacity(0.06)))
        .padding(.horizontal, inset)
        .accessibilityElement(children: .combine)
    }

    private func cardTitle(_ state: VideoBeatsModel.State?) -> String {
        switch state {
        case .found(let analysis):
            isCover ? VideoStudioCopy.coverBeatsTitle(music.displayName, bpm: analysis.bpm) : VideoStudioCopy.bpmLine(analysis.bpm)
        case .noSteadyBeat: VideoStudioCopy.noSteadyBeat
        case .unreadable: VideoStudioCopy.cantReadTrack
        case .finding, nil: VideoStudioCopy.findingBeats
        }
    }

    private func cardDetail(_ state: VideoBeatsModel.State?) -> String? {
        switch state {
        case .found:
            let count = model.beatGrid(for: music)?.ticks.count ?? 0
            if isCover { return VideoStudioCopy.beatsMarkedShort(count, lane: model.laneName(for: music)) }
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
            return VideoStudioCopy.beatsMarked(count, lane: model.laneName(for: music), device: device)
        case .noSteadyBeat: return VideoStudioCopy.snapNeedsClearBeat
        case .unreadable, .finding, nil: return nil
        }
    }
}

/// Beat ticks (FS-12.12 §3) in the beat colour, drawn in one `Canvas` — a
/// three-minute song is hundreds of beats, and a view per tick would make
/// the scroller rebuild them all on every update (D-7).
struct BeatTickMarks: View {
    enum Style { case band, overview }

    let ticks: [BeatGrid.Tick]
    /// Timeline second at the canvas's x = 0.
    let origin: Double
    /// Points per timeline second.
    let scale: Double
    var style: Style = .band

    var body: some View {
        Canvas { context, size in
            for tick in ticks {
                let x = CGFloat((tick.time - origin) * scale)
                guard x >= -4, x <= size.width + 4 else { continue }
                switch style {
                case .band:
                    if tick.isBar {
                        let line = VideoStudioMetrics.barTick
                        let square = VideoStudioMetrics.barTickSquare
                        context.fill(Path(CGRect(x: x - square / 2, y: 0, width: square, height: square)), with: .color(DataColors.timelineBeat))
                        context.fill(Path(CGRect(x: x - line.width / 2, y: 0, width: line.width, height: line.height)), with: .color(DataColors.timelineBeat))
                    } else {
                        let line = VideoStudioMetrics.beatTick
                        context.fill(Path(CGRect(x: x - line.width / 2, y: 0, width: line.width, height: line.height)), with: .color(DataColors.timelineBeat.opacity(0.7)))
                    }
                case .overview:
                    let line = tick.isBar ? VideoStudioMetrics.overviewBarTick : VideoStudioMetrics.overviewBeatTick
                    context.fill(
                        Path(CGRect(x: x - line.width / 2, y: 0, width: line.width, height: line.height)),
                        with: .color(DataColors.timelineBeat.opacity(tick.isBar ? 1 : 0.55))
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
