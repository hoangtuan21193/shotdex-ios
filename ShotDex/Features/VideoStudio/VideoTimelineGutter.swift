import SwiftUI

/// The fixed icon column at the left of the timeline: one glyph per lane, so a
/// row is identifiable at a glance even when its bands are scrolled out of view.
/// Lanes are dynamic now, so the column is built from the same lane counts the
/// content uses and rides the content's vertical offset.
struct VideoTimelineGutter: View {
    @Environment(\.theme) private var theme
    let overlayLaneCount: Int
    let musicLaneCount: Int
    /// Which lane the current selection lives in — that glyph lights up.
    let activeLane: VideoTimelineLane?
    /// The lane stack's vertical scroll offset, so the icons track their rows.
    let offsetY: CGFloat
    /// Present only on a window wide enough for a track header column; the
    /// phone's glyph strip is decorative and needs nothing to act on.
    var model: VideoStudioModel?

    @Environment(\.videoLaneMetrics) private var lanes

    private var showsControls: Bool { lanes.showsTrackControls && model != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(laneOrder, id: \.self) { lane in
                Group {
                    if showsControls, let model, lanes.gutterStyle == .badges {
                        VideoTrackBadgeRow(
                            lane: lane,
                            model: model,
                            isActive: lane == activeLane,
                            height: height(of: lane)
                        )
                    } else if showsControls, let model {
                        VideoTrackHeader(
                            lane: lane,
                            model: model,
                            isActive: lane == activeLane,
                            height: height(of: lane)
                        )
                    } else {
                        icon(lane)
                    }
                }
                .offset(y: showsControls ? laneTop(of: lane) - offsetY : top(of: lane) - offsetY)
            }
        }
        .frame(width: lanes.gutter, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        // A header carries buttons; a glyph strip carries nothing, and used to
        // swallow the vertical scroll that reveals the lanes under it.
        .allowsHitTesting(showsControls)
    }

    /// The lane's own top and height, for a header that fills its row rather
    /// than a glyph that is centred in it.
    private func laneTop(of lane: VideoTimelineLane) -> CGFloat {
        let overlayLanes = max(1, overlayLaneCount)
        switch lane {
        case .captions: return lanes.captionLaneTop
        case .overlay(let index): return lanes.overlayLaneTop(index)
        case .video: return lanes.videoLaneTop(overlayLanes: overlayLanes)
        case .music(let index): return lanes.musicLaneTop(index, overlayLanes: overlayLanes)
        }
    }

    private func height(of lane: VideoTimelineLane) -> CGFloat {
        switch lane {
        case .captions: lanes.caption
        case .overlay: lanes.overlay
        case .video: lanes.video
        case .music: lanes.music
        }
    }

    private var laneOrder: [VideoTimelineLane] {
        (lanes.caption > 0 ? [.captions] : [])
            + (0..<max(1, overlayLaneCount)).map { VideoTimelineLane.overlay($0) }
            + [.video]
            + (0..<max(1, musicLaneCount)).map { VideoTimelineLane.music($0) }
    }

    private func top(of lane: VideoTimelineLane) -> CGFloat {
        let overlayLanes = max(1, overlayLaneCount)
        switch lane {
        case .captions:
            return lanes.captionLaneTop + (lanes.caption - lanes.gutterIcon) / 2
        case .overlay(let index):
            return lanes.overlayLaneTop(index)
                + (lanes.overlay - lanes.gutterIcon) / 2
        case .video:
            return lanes.videoLaneTop(overlayLanes: overlayLanes)
                + (lanes.video - lanes.gutterIcon) / 2
        case .music(let index):
            return lanes.musicLaneTop(index, overlayLanes: overlayLanes)
                + (lanes.music - lanes.gutterIcon) / 2
        }
    }

    /// A glyph per lane — the phone's and the Duo cover's column. It is
    /// decorative: the controls for what is in a lane belong to the thing
    /// that is selected.
    private func icon(_ lane: VideoTimelineLane) -> some View {
        let isActive = lane == activeLane
        let tint = isActive ? DataColors.timelineSelection : theme.tools.secondaryText
        return Image(systemName: lane.systemImage)
            .font(EditorTheme.font(size: lanes.gutterGlyph, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: lanes.gutterIcon, height: lanes.gutterIcon)
            .background(
                RoundedRectangle.app(VideoStudioMetrics.trackRadius)
                    .fill(isActive ? DataColors.timelineSelection.opacity(0.14) : .clear)
            )
            .frame(width: lanes.gutter)
            .accessibilityHidden(true)
    }
}

/// What a lane's Lock and Mute switches read and do — one source for the
/// iPad's track header and the Duo's badge column (FS-12.03b §4).
extension VideoStudioModel {
    /// Nil on a text lane and on an empty music lane: there is nothing there
    /// to hear, and a mute that does nothing is the control to avoid.
    func muteAction(for lane: VideoTimelineLane) -> (() -> Void)? {
        switch lane {
        case .captions, .overlay: nil
        case .video: { self.toggleVideoTrackMuted() }
        case .music(let index):
            musicTracks(inLane: index).isEmpty ? nil : { self.toggleMusicLaneMuted(index) }
        }
    }

    func isLaneMuted(_ lane: VideoTimelineLane) -> Bool {
        switch lane {
        case .captions, .overlay: false
        case .video: isVideoTrackMuted
        case .music(let index): isMusicLaneMuted(index)
        }
    }
}

extension VideoTimelineLane {
    /// "Lock Video" — the label stays while the trait says whether it is on,
    /// so the switch is found by one name in either state.
    var lockLabel: String { VideoStudioCopy.lockLane(switchName) }
    var muteLabel: String { VideoStudioCopy.muteLane(switchName) }
}

/// The Duo inner display's badge column (FS-12.03b §4): the lane's badge,
/// then Lock and Mute as 28pt discs on white 10 %, each answering 32pt wide
/// by the lane's height. No name — 100pt is all the 951pt window spares.
/// A text lane has Lock only; Mute shows only where there is sound.
struct VideoTrackBadgeRow: View {
    @Environment(\.theme) private var theme
    let lane: VideoTimelineLane
    @Bindable var model: VideoStudioModel
    let isActive: Bool
    let height: CGFloat

    private typealias Lanes = VideoStudioMetrics.Lanes

    var body: some View {
        let isLocked = model.isLaneLocked(lane)
        let isMuted = model.isLaneMuted(lane)
        let tint = isActive ? DataColors.timelineSelection : theme.tools.secondaryText
        ZStack(alignment: .leading) {
            Text(lane.badge)
                .font(EditorTheme.font(size: 10, weight: .bold).monospacedDigit())
                .foregroundStyle(isActive ? Color.black : .white)
                .frame(width: Lanes.badgeWidth, height: 18)
                .background(
                    RoundedRectangle.app(VideoStudioMetrics.trackRadius)
                        .fill(isActive ? DataColors.timelineSelection : theme.tools.trackChip)
                )
                .offset(x: Lanes.badgeColumnMargin)
                .accessibilityLabel(Text(verbatim: "\(lane.badge), \(lane.name)"))
            switchDisc(
                systemImage: isLocked ? "lock.fill" : "lock.open",
                isOn: isLocked,
                onTint: .black,
                onDisc: .white,
                label: lane.lockLabel
            ) { model.toggleLaneLock(lane) }
                .offset(x: Lanes.badgeLockX - (Lanes.badgeTouchWidth - Lanes.badgeDisc) / 2)
            if let mute = model.muteAction(for: lane) {
                switchDisc(
                    systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    isOn: isMuted,
                    onTint: DataColors.timelineDestructive,
                    label: lane.muteLabel,
                    action: mute
                )
                .offset(x: Lanes.badgeMuteX - (Lanes.badgeTouchWidth - Lanes.badgeDisc) / 2)
            }
        }
        .foregroundStyle(tint)
        .frame(width: Lanes.badgeColumnWidth, height: height, alignment: .leading)
    }

    private func switchDisc(
        systemImage: String,
        isOn: Bool,
        onTint: Color,
        /// The disc while on — the lock lights white with a black glyph,
        /// like the studio's other on switches (never accent: Export's).
        onDisc: Color = Color.white.opacity(0.10),
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(EditorTheme.font(size: Lanes.badgeGlyph, weight: .medium))
                .foregroundStyle(isOn ? onTint : Color.white.opacity(0.75))
                .frame(width: Lanes.badgeDisc, height: Lanes.badgeDisc)
                .background(Circle().fill(isOn ? onDisc : Color.white.opacity(0.10)))
                .frame(width: Lanes.badgeTouchWidth, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One track header: the lane's badge and name, with lock and mute beside
/// them. Resolve, Final Cut and LumaFusion all put these two switches on the
/// track rather than in an inspector, and for the same reason — they are what
/// you reach for *while* cutting, to stop a drag landing in the wrong lane or
/// to hear the music without the camera audio under it.
///
/// The iPad's card (FS-12.03b §4): badge, name, then Lock and Mute on one
/// line — every iPad lane is at least 44 tall. The text lane has Lock only.
struct VideoTrackHeader: View {
    @Environment(\.theme) private var theme
    let lane: VideoTimelineLane
    @Bindable var model: VideoStudioModel
    let isActive: Bool
    let height: CGFloat

    private typealias Lanes = VideoStudioMetrics.Lanes

    /// A track's own controls cannot be taller than the track: a hit shape
    /// that spills upward steals the taps of the lane above it. 44 on every
    /// iPad lane (the shortest, text, is 44).
    private var buttonHeight: CGFloat { min(Lanes.trackHeaderSwitch.height, height) }
    private var isLocked: Bool { model.isLaneLocked(lane) }
    private var tint: Color { isActive ? DataColors.timelineSelection : .white }

    var body: some View {
        HStack(spacing: 0) {
            title
            Spacer(minLength: 0)
            lockButton
            if muteAction != nil { muteButton }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(width: Lanes.trackHeaderCardWidth, height: height)
        .background(
            RoundedRectangle.app(AppTheme.Radius.sm)
                .fill(isActive ? DataColors.timelineSelection.opacity(0.12) : theme.tools.trackChip)
        )
        .padding(.leading, Lanes.trackHeaderCardInset)
        .frame(width: Lanes.trackHeaderWidth + Lanes.trackHeaderCardInset, height: height, alignment: .leading)
    }

    private var title: some View {
        HStack(spacing: 8) {
            Text(lane.badge)
                .font(EditorTheme.font(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(isActive ? Color.black : Color.white)
                .frame(width: Lanes.trackHeaderBadge.width, height: Lanes.trackHeaderBadge.height)
                .background(
                    RoundedRectangle.app(VideoStudioMetrics.trackRadius)
                        .fill(isActive ? DataColors.timelineSelection : Color.white.opacity(0.14))
                )
            Text(lane.name)
                .font(EditorTheme.font(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: Lanes.trackHeaderNameWidth, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(lane.badge), \(lane.name)"))
    }

    private var lockButton: some View {
        Button { model.toggleLaneLock(lane) } label: {
            Image(systemName: isLocked ? "lock.fill" : "lock.open")
                .font(EditorTheme.font(size: 15, weight: .regular))
                .foregroundStyle(isLocked ? Color.white : theme.tools.secondaryText)
                .frame(width: Lanes.trackHeaderSwitch.width, height: buttonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: lane.lockLabel))
        .accessibilityAddTraits(isLocked ? .isSelected : [])
    }

    private var muteAction: (() -> Void)? { model.muteAction(for: lane) }
    private var isMuted: Bool { model.isLaneMuted(lane) }

    private var muteButton: some View {
        Button { muteAction?() } label: {
            Image(systemName: isMuted ? "speaker.slash" : "speaker.wave.2")
                .font(EditorTheme.font(size: 15, weight: .regular))
                .foregroundStyle(isMuted ? DataColors.timelineDestructive : theme.tools.secondaryText)
                .frame(width: Lanes.trackHeaderSwitch.width, height: buttonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: lane.muteLabel))
        .accessibilityAddTraits(isMuted ? .isSelected : [])
    }
}
