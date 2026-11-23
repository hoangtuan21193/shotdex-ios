import AppKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// The board's timeline numbers at 1440×900 (`MAC_VideoStudio`, y 556…900):
/// tool row 44, ruler 28, lanes T 28 · V 76 · A 36 under a 140 header
/// column, the drop row last.
enum MacVideoTimelineMetrics {
    static let toolRowHeight: CGFloat = 44
    static let toolButton: CGFloat = 28
    static let toolPitch: CGFloat = 30
    static let rulerHeight: CGFloat = 28
    static let headerLeading: CGFloat = 8
    static let headerWidth: CGFloat = 140
    /// Header column to the first second of the lanes (x 148 → 157).
    static let headerGap: CGFloat = 9
    static let overlayLaneHeight: CGFloat = 28
    static let videoLaneHeight: CGFloat = 76
    static let musicLaneHeight: CGFloat = 36
    static let laneGap: CGFloat = 6
    static let dropRowHeight: CGFloat = 40
    /// Between two music lanes the board leaves 8, elsewhere 6; none under the ruler.
    static let musicLaneGap: CGFloat = 8
    static let headerChip = CGSize(width: 26, height: 20)
    /// The header's fixed slots: name at x 44, Lock 96, Mute 122 (from the window's edge).
    static let headerNameWidth: CGFloat = 52
    static let headerSwitch: CGFloat = 22
    static let headerSwitchGap: CGFloat = 4
    static let toolGroupGap: CGFloat = 17
    static let addButtonHeight: CGFloat = 26
    static let addButtonGap: CGFloat = 6
    static let zoomSliderSize = CGSize(width: 110, height: 18)
    static let rulerTick: CGFloat = 8
    static let marker = CGSize(width: 10, height: 12)
    static let markerTop: CGFloat = 4
    static let playheadHead = CGSize(width: 12, height: 14)
    /// The head stands 2pt above the ruler (board y 598 on a ruler at 600).
    static let playheadRise: CGFloat = 2
    static let fadeHandle: CGFloat = 8
    static let chipInset: CGFloat = 6
    static let durationChipTrailing: CGFloat = 7
    static let dropDash: [CGFloat] = [4, 4]
    /// A locked lane, its header and its items.
    static let lockedOpacity: Double = 0.5
    /// Edge-drag snap, in points of pointer (iOS: 8 of finger).
    static let snapPoints: CGFloat = 8
    /// The hit zone of a block's edge handle.
    static let edgeHandle: CGFloat = 6
    /// Pointer travel before a block drag starts (a click stays a click).
    static let dragThreshold: CGFloat = 4
    static let insertionLine: CGFloat = 2
    static let edgeBar: CGFloat = 2
    /// An edge drag starts after 3pt, so a slightly shaky click on the edge still selects.
    static let edgeDragThreshold: CGFloat = 3
    /// A block being dragged, faded so the seam under it shows.
    static let dragOpacity: Double = 0.75
    /// The trim and snap chips on the ruler (board `MAC_VideoClipSelected`).
    static let rulerChipHeight: CGFloat = 22
    static let chipCorner: CGFloat = 6
    /// Playback follow: page when the playhead is this close to the right
    /// edge, and land it this far into the view.
    static let followMargin: CGFloat = 40
    static let followLead: CGFloat = 0.2
    /// One zoom step (Zoom In/Out, ⌘= / ⌘-).
    static let zoomStep: CGFloat = 1.25

    /// The gap above `lane` in `lanes` (none under the ruler).
    static func gap(before lane: VideoTimelineLane, in lanes: [VideoTimelineLane]) -> CGFloat {
        guard let index = lanes.firstIndex(of: lane), index > 0 else { return 0 }
        if case .music = lane, case .music = lanes[index - 1] { return musicLaneGap }
        return laneGap
    }
    static let blockRadius: CGFloat = 6
    static let chipRadius: CGFloat = 4
    static let transitionBadge: CGFloat = 20
    /// The zoom the board draws (24 s across 1248 pt), and the slider's ends.
    static let defaultPointsPerSecond: CGFloat = 52
    static let pointsPerSecondRange: ClosedRange<CGFloat> = TimelineZoomMath.floor...TimelineZoomMath.standardCeiling
    /// Room after the last second, so the end can be seen and dropped on.
    static let trailingRoom: CGFloat = 24

    static func height(of lane: VideoTimelineLane) -> CGFloat {
        switch lane {
        case .captions, .overlay: overlayLaneHeight
        case .video: videoLaneHeight
        case .music: musicLaneHeight
        }
    }
}

/// What the lanes hold, worked out once per change of the project rather
/// than once per lane and per block (the model's lane assignments are
/// computed properties).
struct MacTimelineLayout {
    let placements: [VideoTimelineMath.Placement]
    let overlayLane: [UUID: Int]
    let musicLane: [UUID: Int]
    let lanes: [VideoTimelineLane]

    @MainActor
    init(_ model: VideoStudioModel) {
        placements = model.clipPlacements
        overlayLane = model.overlayLaneAssignment
        musicLane = model.musicLaneAssignment
        let overlayLanes = max(1, (overlayLane.values.max() ?? -1) + 1)
        let musicLanes = max(1, (musicLane.values.max() ?? -1) + 1)
        lanes = (0..<overlayLanes).map { .overlay($0) } + [.video] + (0..<musicLanes).map { .music($0) }
    }

    func musicTracks(_ tracks: [MusicTrack], inLane lane: Int) -> [MusicTrack] {
        tracks.filter { (musicLane[$0.id] ?? 0) == lane }
    }
}

/// The timeline (FS-12.03/03b on the Mac, row 49b2): what is in the project,
/// where the playhead is, and the switches of each lane. Clicking selects an
/// item or moves the playhead; editing on it is row 49c.
struct MacVideoTimeline: View {
    @Bindable var model: VideoStudioModel
    @Environment(MacDependencies.self) private var dependencies
    /// Points a second. Starts fitted to the window, as the board draws it.
    @State private var pointsPerSecond = MacVideoTimelineMetrics.defaultPointsPerSecond
    @State private var hasFitted = false
    @State private var laneWidth: CGFloat = 0
    @State private var scroll = ScrollPosition(edge: .leading)
    /// The lanes' x on screen (content points): what is drawn and loaded.
    @State private var visible: ClosedRange<CGFloat> = 0...1440
    /// Pinch: the zoom when the pinch began.
    @State private var pinchStart: CGFloat?

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        let layout = MacTimelineLayout(model)
        VStack(spacing: 0) {
            MacVideoTimelineToolRow(model: model, pointsPerSecond: pointsPerSecond, zoom: zoom, fit: fit)
                .frame(height: M.toolRowHeight)
            HStack(alignment: .top, spacing: 0) {
                headers(layout)
                    .frame(width: M.headerWidth)
                    .padding(.leading, M.headerLeading)
                    .padding(.trailing, M.headerGap)
                GeometryReader { proxy in
                    ScrollView(.horizontal) {
                        MacVideoTimelineCanvas(model: model, photoLibrary: dependencies.photoLibrary,
                                               pointsPerSecond: pointsPerSecond, layout: layout, visible: drawn,
                                               dropMedia: { ids, boundary in dependencies.videoStudio.add(ids: ids, atBoundary: boundary) })
                            .frame(width: max(proxy.size.width, contentWidth), alignment: .leading)
                    }
                    .scrollPosition($scroll)
                    .scrollIndicators(.automatic)
                    .onScrollGeometryChange(for: CGRect.self, of: \.visibleRect) { _, rect in
                        visible = rect.minX...max(rect.minX + 1, rect.maxX)
                    }
                    // Pinch on the trackpad zooms around the playhead.
                    .gesture(MagnifyGesture()
                        .onChanged { value in
                            let start = pinchStart ?? pointsPerSecond
                            pinchStart = start
                            zoom(to: start * value.magnification)
                        }
                        .onEnded { _ in pinchStart = nil })
                    .onAppear { laneWidth = proxy.size.width; fitOnce() }
                    .onChange(of: proxy.size.width) { _, width in laneWidth = width }
                }
            }
        }
        // ⌫ / ⌦ delete the selected item (FS-18.04 §5f) — from the studio
        // window's own key stream, never while a text field has the keys.
        // Escape while dragging lets the drag go (nothing changes) and is not
        // also a Deselect; ⌫ on a locked lane beeps. Every other key is the
        // Clip menu's.
        .background(MacVideoKeyMonitor { event in
            guard !event.isARepeat, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
            if event.keyCode == 53, MacTimelineDragTracker.isDragging {
                // Cleared here too: a drag the system took away before it
                // moved never reaches its own cleanup, and Esc must not
                // stay swallowed.
                MacTimelineDragTracker.isDragging = false
                NotificationCenter.default.post(name: .macTimelineCancelDrag, object: nil)
                return true
            }
            if event.keyCode == 51 || event.keyCode == 117, model.inspectorTarget != .none, selectionIsLocked(layout) {
                NSSound.beep()
                return true
            }
            // ⌦ is Delete too (the list names ⌫), through the same gate.
            if event.keyCode == 117, model.inspectorTarget != .none {
                _ = VideoKeyboardRouter.perform(.delete, model: model)
                return true
            }
            return false
        })
        // Clip › Zoom In / Zoom Out (⌘+ / ⌘−): ×2 a press around the playhead (FS-12.17b §3).
        .onChange(of: model.zoomStepRequest) { _, request in zoom(to: request.zoomsIn ? pointsPerSecond * 2 : pointsPerSecond / 2) }
        .onChange(of: model.totalDuration) { fitOnce() }
        .onChange(of: model.fitToWindowToken) { fit() }
        // Playing past the visible edge: the lanes page along so the
        // playhead stays in view (a hand scroll in between is left alone
        // until the playhead leaves the view again).
        // Not only while playing: a jump to a clip off screen (one just
        // appended from the browser, Go to End) brings it into view too.
        .onChange(of: model.currentTime) { _, time in
            guard !model.isScrubbing else { return }
            let x = CGFloat(time) * pointsPerSecond
            let width = visible.upperBound - visible.lowerBound
            if x > visible.upperBound - M.followMargin || x < visible.lowerBound {
                scroll.scrollTo(x: max(0, x - width * M.followLead))
            }
        }
    }

    /// One viewport each side of the visible part: drawn ahead of a scroll.
    private var drawn: ClosedRange<CGFloat> {
        let width = visible.upperBound - visible.lowerBound
        return max(0, visible.lowerBound - width)...(visible.upperBound + width)
    }

    private var contentWidth: CGFloat {
        CGFloat(model.totalDuration) * pointsPerSecond + M.trailingRoom
    }

    private func headers(_ layout: MacTimelineLayout) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: M.rulerHeight)
            ForEach(layout.lanes, id: \.self) { lane in
                MacVideoLaneHeader(model: model, lane: lane, layout: layout)
                    .frame(height: M.height(of: lane))
                    .padding(.top, M.gap(before: lane, in: layout.lanes))
            }
        }
    }

    private func selectionIsLocked(_ layout: MacTimelineLayout) -> Bool {
        if model.selectedClipID != nil || !model.selectedClipIDs.isEmpty { return model.isLaneLocked(.video) }
        if let id = model.selectedOverlayID { return model.isLaneLocked(.overlay(layout.overlayLane[id] ?? 0)) }
        if let id = model.selectedMusicID { return model.isLaneLocked(.music(layout.musicLane[id] ?? 0)) }
        return false
    }

    /// A new zoom, keeping the playhead where it is on screen.
    private func zoom(to target: CGFloat) {
        let new = min(max(target, M.pointsPerSecondRange.lowerBound), M.pointsPerSecondRange.upperBound)
        guard abs(new - pointsPerSecond) > 0.01 else { return }
        let time = CGFloat(model.currentTime)
        let onScreen = time * pointsPerSecond - visible.lowerBound
        pointsPerSecond = new
        scroll.scrollTo(x: max(0, time * new - onScreen))
    }

    /// The whole project across the lanes' width (Fit Timeline).
    private func fit() {
        guard model.totalDuration > 0, laneWidth > 0 else { return }
        let fitted = (laneWidth - M.trailingRoom) / CGFloat(model.totalDuration)
        pointsPerSecond = min(max(fitted, M.pointsPerSecondRange.lowerBound), M.pointsPerSecondRange.upperBound)
        scroll.scrollTo(x: 0)
    }

    private func fitOnce() {
        guard !hasFitted, model.totalDuration > 0, laneWidth > 0 else { return }
        hasFitted = true
        fit()
    }
}

// MARK: Tool row

/// Select, the edit tools at the playhead, Marker, Snapping; Text, Music…,
/// Sticker…; zoom. The edit tools are wired in row 49c, the add buttons in
/// rows 50/51 — drawn now, faded, with a help tag.
private struct MacVideoTimelineToolRow: View {
    @Bindable var model: VideoStudioModel
    let pointsPerSecond: CGFloat
    let zoom: (CGFloat) -> Void
    let fit: () -> Void

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        HStack(spacing: 0) {
            later {
                HStack(spacing: 6) {
                    Image(systemName: "cursorarrow")
                    Text("Select", comment: "Mac Video Studio timeline: the Select tool")
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: M.toolButton)
                .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
            }
            .accessibilityLabel(String(localized: "Select Tool", comment: "Mac Video Studio timeline"))
            .padding(.trailing, M.toolGroupGap)
            // Its own view: it reads the clip under the playhead, so only it
            // redraws while playing, not the whole row.
            MacVideoEditTools(model: model)
            Spacer(minLength: 16)
            HStack(spacing: M.addButtonGap) {
                // A title at the playhead, selected, its words ready to type (FS-12.04 §3).
                // The first text lane locked: a new title would land where it cannot be edited.
                let canAddText = !model.isFrameTrimming && !model.isLaneLocked(.overlay(0))
                Button {
                    let id = model.addTextFromPanel()
                    // As iOS opens Edit with the keyboard: type straight away.
                    DispatchQueue.main.async { NotificationCenter.default.post(name: .macVideoEditTitleWords, object: id) }
                } label: {
                    Label(String(localized: "Text", comment: "Mac Video Studio timeline: adds a text"), systemImage: "textformat")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(height: M.addButtonHeight)
                        .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(canAddText ? MacTheme.Editor.label : MacTheme.Editor.dim)
                .disabled(!canAddText)
                .help(canAddText ? String(localized: "Add Text at the playhead", comment: "Mac Video Studio timeline: Add Text help")
                                 : model.isFrameTrimming ? String(localized: "Finish or cancel the frame trim first", comment: "Mac Video Studio clip inspector: Discard off during a frame trim")
                                 : String(localized: "The text lane is locked", comment: "Mac Video Studio timeline: Add Text off on a locked text lane"))
                .accessibilityLabel(String(localized: "Add Text", comment: "Mac Video Studio timeline"))
                addButton("music.note", String(localized: "Music…", comment: "Mac Video Studio timeline: adds music"),
                          label: String(localized: "Add Music…", comment: "Mac Video Studio timeline"))
                addButton("face.smiling", String(localized: "Sticker…", comment: "Mac Video Studio timeline: adds a sticker"),
                          label: String(localized: "Add Sticker…", comment: "Mac Video Studio timeline"))
            }
            .padding(.trailing, 18)
            zoomControls
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
    }

    private var zoomControls: some View {
        HStack(spacing: 6) {
            MacVideoIconButton(systemImage: "minus.magnifyingglass", label: String(localized: "Zoom Out", comment: "Mac Video Studio timeline"), shortcut: .zoomOut) {
                zoom(pointsPerSecond / M.zoomStep)
            }
            // A log slider: each step is the same share of the zoom.
            Slider(value: Binding(
                get: { log(pointsPerSecond) },
                set: { zoom(exp($0)) }
            ), in: log(M.pointsPerSecondRange.lowerBound)...log(M.pointsPerSecondRange.upperBound))
            // Regular, not small: the small slider is 14pt tall, under the 20×16 every
            // control gets (FS-18.01 §9, AC-13); the board's knob is 16 on an 18 row.
            .controlSize(.regular)
            .frame(width: M.zoomSliderSize.width, height: M.zoomSliderSize.height)
            .accessibilityLabel(String(localized: "Timeline Zoom", comment: "Mac Video Studio timeline"))
            MacVideoIconButton(systemImage: "plus.magnifyingglass", label: String(localized: "Zoom In", comment: "Mac Video Studio timeline"), shortcut: .zoomIn) {
                zoom(pointsPerSecond * M.zoomStep)
            }
            MacVideoIconButton(systemImage: "arrow.left.and.right", label: String(localized: "Fit Timeline", comment: "Mac Video Studio timeline"), shortcut: .fitTimeline, action: fit)
        }
    }

    private func addButton(_ symbol: String, _ title: String, label: String) -> some View {
        later {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: M.addButtonHeight)
                .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
        }
        .accessibilityLabel(label)
    }

    /// A control of a later row: its board look, faded, disabled, said.
    private func later(@ViewBuilder _ content: () -> some View) -> some View {
        Button {} label: { content() }
            .buttonStyle(.plain)
            .foregroundStyle(MacTheme.Editor.label)
            .opacity(MacVideoStudioMetrics.laterOpacity)
            .disabled(true)
            .help(MacVideoStudioTopBar.laterHelp)
    }
}

/// The edits at the playhead (FS-12.03b §2, FS-12.05): Split, Trim Start,
/// Trim End, Freeze Frame, Delete — each on the clip under the playhead, one
/// undo step, off where it cannot act; then Marker and Snapping.
private struct MacVideoEditTools: View {
    @Bindable var model: VideoStudioModel

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        // One read of the placements a redraw (this view follows the playhead).
        let time = model.currentTime
        let placements = model.clipPlacements
        let index = VideoTimelineMath.clipIndex(at: time, placements: placements)
        let clip = index.flatMap { model.recipe.clips.indices.contains($0) && $0 < placements.count ? model.recipe.clips[$0] : nil }
        let placement = index.flatMap { $0 < placements.count ? placements[$0] : nil }
        // An open frame trim owns the clip until ✓ or ✕ (FS-12.17).
        let editable = !model.isLaneLocked(.video) && !model.isFrameTrimming
        let canSplit = editable && clip.flatMap { clip in placement.map { VideoSplitMath.split(clip, atLocalTime: time - $0.start) != nil } } == true
        let trimBlock = placement.flatMap { VideoClipTrimMath.availability(clipStart: $0.start, clipDuration: $0.duration, playhead: time) }
        let canTrim = editable && clip != nil && trimBlock == nil
        let markerHere = model.marker(near: time)
        HStack(spacing: M.toolPitch - M.toolButton) {
            MacVideoIconButton(systemImage: "scissors", label: String(localized: "Split at Playhead", comment: "Mac Video Studio timeline"),
                               isEnabled: canSplit, help: canSplit ? nil : whyNot(clip: clip, edge: true), shortcut: .split,
                               size: CGSize(width: M.toolButton, height: M.toolButton)) { model.splitClipUnderPlayhead() }
            MacVideoIconButton(systemImage: "arrow.left.to.line", label: String(localized: "Trim Start to Playhead", comment: "Mac Video Studio timeline"),
                               isEnabled: canTrim, help: canTrim ? nil : whyNot(clip: clip, edge: trimBlock == .playheadOutsideClip), shortcut: .trimStart,
                               size: CGSize(width: M.toolButton, height: M.toolButton)) { model.trimToPlayhead(.start) }
            MacVideoIconButton(systemImage: "arrow.right.to.line", label: String(localized: "Trim End to Playhead", comment: "Mac Video Studio timeline"),
                               isEnabled: canTrim, help: canTrim ? nil : whyNot(clip: clip, edge: trimBlock == .playheadOutsideClip), shortcut: .trimEnd,
                               size: CGSize(width: M.toolButton, height: M.toolButton)) { model.trimToPlayhead(.end) }
            // A still has nothing to freeze.
            let canFreeze = editable && clip != nil && clip?.kind != .photo
            MacVideoIconButton(systemImage: "snowflake", label: String(localized: "Freeze Frame", comment: "Mac Video Studio timeline"),
                               isEnabled: canFreeze,
                               help: canFreeze
                                   ? String(localized: "Freeze Frame — the held frame goes after this clip", comment: "Mac Video Studio timeline: where the freeze lands")
                                   : clip?.kind == .photo
                                       ? String(localized: "Freeze Frame holds a frame of a video clip", comment: "Mac Video Studio timeline: Freeze Frame off on a photo")
                                       : whyNot(clip: clip, edge: false),
                               size: CGSize(width: M.toolButton, height: M.toolButton)) { freeze(after: index) }
            // The clip under the playhead (FS-12.03b §2), named in the help so
            // a selected clip elsewhere is not taken for the target.
            let canDelete = editable && clip != nil && model.recipe.clips.count > 1
            MacVideoIconButton(systemImage: "trash", label: VideoStudioCopy.deleteClipAtPlayhead,
                               isEnabled: canDelete, help: canDelete
                                   ? clip.map { String(localized: "Delete \(VideoItemTitle.clipName($0.kind, index: index ?? 0)) (the clip at the playhead)", comment: "Mac Video Studio timeline: Delete's help, naming its target") }
                                   : (clip != nil && model.recipe.clips.count <= 1
                                       ? String(localized: "A video needs at least one clip", comment: "Mac Video Studio timeline: Delete off on the last clip")
                                       : whyNot(clip: clip, edge: false)),
                               tint: MacTheme.Timeline.destructive,
                               size: CGSize(width: M.toolButton, height: M.toolButton)) { model.deleteClipUnderPlayhead() }
        }
        HStack(spacing: M.toolPitch - M.toolButton) {
            // As iOS: on a marker the button gives it its next colour; a
            // marker is removed from its menu on the ruler.
            MacVideoIconButton(systemImage: "bookmark",
                               label: markerHere == nil ? String(localized: "Add Marker", comment: "Mac Video Studio timeline")
                                                        : String(localized: "Change Marker Color", comment: "Mac Video Studio timeline: the playhead is on a marker"),
                               shortcut: .addMarker,
                               size: CGSize(width: M.toolButton, height: M.toolButton)) {
                if let markerHere { model.cycleMarkerColor(markerHere.id) } else { model.addMarker() }
            }
            MacVideoIconButton(systemImage: "arrow.right.and.line.vertical.and.arrow.left", label: String(localized: "Snapping", comment: "Mac Video Studio timeline"),
                               isOn: model.snapsToEdits,
                               help: model.snapsToEdits
                                   ? String(localized: "Snapping is on: moved music and captions land on cuts and markers (N)", comment: "Mac Video Studio timeline")
                                   : String(localized: "Snapping is off (N)", comment: "Mac Video Studio timeline"),
                               size: CGSize(width: M.toolButton, height: M.toolButton)) { model.snapsToEdits.toggle() }
                .accessibilityValue(model.snapsToEdits ? String(localized: "On", comment: "Mac Video Studio: a switch is on")
                                                       : String(localized: "Off", comment: "Mac Video Studio: a switch is off"))
        }
        .padding(.leading, M.toolGroupGap)
    }
}

extension MacVideoEditTools {
    /// Freeze Frame, then the new still picked and the playhead at its start,
    /// so the user sees where the held frame went (after the clip, FS-12.05).
    func freeze(after index: Int?) {
        let count = model.recipe.clips.count
        model.freezeUnderPlayhead()
        guard let index, model.recipe.clips.count == count + 1, index + 1 < model.recipe.clips.count else { return }
        model.selectClip(model.recipe.clips[index + 1].id)
        let placements = model.clipPlacements
        if index + 1 < placements.count { model.seek(to: placements[index + 1].start) }
    }

    /// Why a tool at the playhead is off, for its help tag.
    func whyNot(clip: VideoClip?, edge: Bool) -> String {
        if model.isFrameTrimming {
            return String(localized: "Finish the frame trim first", comment: "Mac Video Studio timeline: a tool is off during a frame trim")
        }
        if model.isLaneLocked(.video) {
            return String(localized: "The Video lane is locked", comment: "Mac Video Studio timeline: a tool is off on a locked lane")
        }
        if clip == nil {
            return String(localized: "Move the playhead onto a clip", comment: "Mac Video Studio timeline: a tool is off past the end")
        }
        return edge
            ? String(localized: "The playhead is on the clip's edge", comment: "Mac Video Studio timeline: nothing to cut at an edge")
            : String(localized: "What would be left is too short", comment: "Mac Video Studio timeline: a trim would leave too short a clip")
    }
}

/// "−0:00.8 · 5.4 s" on the ruler at the trimmed edge, and "Snapped" when
/// it stuck to a cut, a marker or the playhead.
private struct MacTrimRulerChip: View {
    let model: VideoStudioModel
    let placements: [VideoTimelineMath.Placement]
    let pointsPerSecond: CGFloat
    let snapped: Bool

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        if let trim = model.edgeTrimPreview,
           let index = model.recipe.clips.firstIndex(where: { $0.id == trim.clipID }), index < placements.count {
            let placement = placements[index]
            let edgeTime = (trim.edge == .leading ? placement.start : placement.end) + trim.appliedDelta
            HStack(spacing: 6) {
                Text(verbatim: "\(trim.appliedDelta < 0 ? "−" : "+")\(VideoStudioMetrics.captionTime(abs(trim.appliedDelta))) · \(String(format: "%.1f s", trim.result.duration))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.label)
                    .padding(.horizontal, 8)
                    .frame(height: M.rulerChipHeight)
                    .background(MacTheme.Editor.control, in: RoundedRectangle(cornerRadius: M.chipCorner))
                    .overlay(RoundedRectangle(cornerRadius: M.chipCorner).strokeBorder(MacTheme.Editor.glassStroke))
                if snapped {
                    Text("Snapped", comment: "Mac Video Studio timeline: the trimmed edge stuck to a cut, marker or the playhead")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .frame(height: M.rulerChipHeight)
                        .background(MacTheme.Timeline.selection, in: RoundedRectangle(cornerRadius: M.chipCorner))
                }
            }
            .fixedSize()
            .offset(x: max(0, CGFloat(edgeTime) * pointsPerSecond - 60), y: 2)
            .allowsHitTesting(false)
        }
    }
}

extension Notification.Name {
    /// Escape during a timeline drag: the drag ends without an edit.
    static let macTimelineCancelDrag = Notification.Name("macTimelineCancelDrag")
}

// MARK: Keys

/// Hears key presses sent to this view's window — not to a text field in it
/// (typing stays typing) — and lets `handle` take them.
struct MacVideoKeyMonitor: NSViewRepresentable {
    let handle: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Probe { Probe(handle: handle) }
    func updateNSView(_ view: Probe, context: Context) { view.handle = handle }

    final class Probe: NSView {
        var handle: (NSEvent) -> Bool
        private var monitor: Any?

        init(handle: @escaping (NSEvent) -> Bool) {
            self.handle = handle
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// Invisible: clicks go through to the controls drawn over it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      !(window.firstResponder is NSText) else { return event }
                return MainActor.assumeIsolated { self.handle(event) } ? nil : event
            }
        }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

// MARK: Drags

/// Whether any timeline block is being dragged (Escape cancels it then).
@MainActor
enum MacTimelineDragTracker {
    static var isDragging = false
}

enum MacTimelineEdge { case leading, trailing }
enum MacTimelineDragPhase { case changed, ended, cancelled }

/// A block that can be dragged along its lane and trimmed at both edges.
/// It draws the drag live (moved, longer, shorter) and hands the model the
/// result: `move` with the travel and the pointer's x in the block, `edge`
/// with each phase.
struct MacTimelineDragBox<Content: View>: View {
    struct Move {
        let changed: (CGFloat, CGFloat) -> Void
        let ended: (CGFloat, CGFloat) -> Void
        let cancelled: () -> Void
    }

    let x: CGFloat
    let width: CGFloat
    let isEnabled: Bool
    /// Off where the end cannot move yet (music whose length is unknown).
    var trailingEnabled = true
    let move: Move
    let edge: (MacTimelineEdge, CGFloat, MacTimelineDragPhase) -> Void
    @ViewBuilder let content: (CGFloat) -> Content

    @State private var moveDx: CGFloat = 0
    @State private var leadDx: CGFloat = 0
    @State private var trailDx: CGFloat = 0
    @GestureState private var isMoving = false
    /// The edge being dragged; reset by SwiftUI when the drag dies without
    /// an end (the window losing the mouse), which sends `.cancelled`.
    @GestureState private var heldEdge: MacTimelineEdge?
    /// Escape pressed during this drag: its end commits nothing.
    @State private var isCancelled = false

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        let liveWidth = max(2, width - leadDx + trailDx)
        content(liveWidth)
            .overlay(alignment: .leading) { handle(.leading) }
            .overlay(alignment: .trailing) { handle(.trailing) }
            // The edge being trimmed, drawn in the timeline's colour.
            .overlay(alignment: leadDx != 0 ? .leading : .trailing) {
                if leadDx != 0 || trailDx != 0 {
                    Rectangle().fill(MacTheme.Timeline.selection).frame(width: M.edgeBar).allowsHitTesting(false)
                }
            }
            .opacity(moveDx == 0 ? 1 : M.dragOpacity)
            .zIndex(moveDx == 0 ? 0 : 1)
            .offset(x: x + leadDx + moveDx)
            // Global space: the block moves under the pointer, its own space would too.
            .gesture(DragGesture(minimumDistance: M.dragThreshold, coordinateSpace: .global)
                .updating($isMoving) { _, moving, _ in moving = true }
                .onChanged { value in
                    guard isEnabled, !isCancelled else { return }
                    MacTimelineDragTracker.isDragging = true
                    moveDx = value.translation.width
                    move.changed(value.translation.width, value.location.x)
                }
                .onEnded { value in
                    let wasMoving = moveDx != 0
                    moveDx = 0
                    MacTimelineDragTracker.isDragging = false
                    defer { isCancelled = false }
                    guard isEnabled, !isCancelled else { if wasMoving { move.cancelled() }; return }
                    move.ended(value.translation.width, value.location.x)
                },
                including: isEnabled ? .all : .subviews)
            .onChange(of: isMoving) { _, moving in
                // A drag the system took away: nothing moves.
                guard !moving else { return }
                MacTimelineDragTracker.isDragging = false
                if moveDx != 0 { moveDx = 0; move.cancelled() }
            }
            .onChange(of: heldEdge) { _, edgeNow in
                // An edge drag that died without an end: the model lets go.
                guard edgeNow == nil else { return }
                MacTimelineDragTracker.isDragging = false
                if leadDx != 0 || trailDx != 0 { cancelEdge() }
            }
            .onDisappear {
                if leadDx != 0 || trailDx != 0 { cancelEdge() }
                if moveDx != 0 { moveDx = 0; MacTimelineDragTracker.isDragging = false; move.cancelled() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .macTimelineCancelDrag)) { _ in
                guard moveDx != 0 || leadDx != 0 || trailDx != 0 else { return }
                isCancelled = true
                if moveDx != 0 { moveDx = 0; move.cancelled() }
                if leadDx != 0 || trailDx != 0 { cancelEdge() }
            }
    }

    private func handleEnabled(_ side: MacTimelineEdge) -> Bool {
        isEnabled && (side == .leading || trailingEnabled)
    }

    private func cancelEdge() {
        MacTimelineDragTracker.isDragging = false
        let side: MacTimelineEdge = leadDx != 0 ? .leading : .trailing
        leadDx = 0
        trailDx = 0
        edge(side, 0, .cancelled)
    }

    private func handle(_ side: MacTimelineEdge) -> some View {
        Color.clear
            .frame(width: M.edgeHandle)
            .contentShape(Rectangle())
            .pointerStyle(handleEnabled(side) ? .columnResize : nil)
            // Over the block's own drag: an edge press trims, never moves.
            .highPriorityGesture(DragGesture(minimumDistance: M.edgeDragThreshold, coordinateSpace: .global)
                .updating($heldEdge) { _, held, _ in held = side }
                .onChanged { value in
                    guard isEnabled, !isCancelled else { return }
                    MacTimelineDragTracker.isDragging = true
                    if side == .leading { leadDx = value.translation.width } else { trailDx = value.translation.width }
                    edge(side, value.translation.width, .changed)
                }
                .onEnded { value in
                    let wasTrimming = leadDx != 0 || trailDx != 0
                    leadDx = 0
                    trailDx = 0
                    MacTimelineDragTracker.isDragging = false
                    defer { isCancelled = false }
                    // Locked, a frame trim opened meanwhile, or Escape: let go, change nothing.
                    guard isEnabled, !isCancelled else { if wasTrimming { edge(side, 0, .cancelled) }; return }
                    edge(side, value.translation.width, .ended)
                })
            // A locked block's edge is just its edge: a click there selects.
            .allowsHitTesting(handleEnabled(side))
            .accessibilityHidden(true)
    }
}

/// Media from the browser dragged over the video lane: the seam under the
/// pointer lights, a drop inserts there.
struct MacTimelineMediaDrop: DropDelegate {
    let isEnabled: Bool
    let hover: (CGFloat?) -> Void
    let drop: ([String], CGFloat) -> Void

    static let prefix = "shotdex-media:"

    func validateDrop(info: DropInfo) -> Bool { isEnabled && info.hasItemsConforming(to: [.plainText]) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isEnabled else { return DropProposal(operation: .forbidden) }
        hover(info.location.x)
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) { hover(nil) }

    func performDrop(info: DropInfo) -> Bool {
        hover(nil)
        guard isEnabled, let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let x = info.location.x
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, text.hasPrefix(Self.prefix) else { return }
            let ids = text.dropFirst(Self.prefix.count).split(separator: "\n").map(String.init)
            Task { @MainActor in drop(ids, x) }
        }
        return true
    }
}

// MARK: Lane headers

/// "V1 Video" with Lock and Mute (Mute only where there is sound).
private struct MacVideoLaneHeader: View {
    @Bindable var model: VideoStudioModel
    let lane: VideoTimelineLane
    let layout: MacTimelineLayout

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        let locked = model.isLaneLocked(lane)
        // Fixed slots as the board: chip x 14, name 44, Lock 96, Mute 122.
        HStack(spacing: 0) {
            Text(verbatim: lane.badge)
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(MacTheme.Editor.label)
                .frame(width: M.headerChip.width, height: M.headerChip.height)
                .background(MacTheme.Timeline.trackChip, in: RoundedRectangle(cornerRadius: M.chipRadius))
                .padding(.trailing, 4)
            Text(verbatim: lane.switchName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(MacTheme.Editor.label)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: M.headerNameWidth, alignment: .leading)
            MacVideoIconButton(systemImage: locked ? "lock.fill" : "lock",
                               label: locked ? String(localized: "Unlock \(lane.switchName)", comment: "Mac Video Studio timeline: lane switch")
                                             : String(localized: "Lock \(lane.switchName)", comment: "Mac Video Studio timeline: lane switch"),
                               isOn: locked, size: CGSize(width: M.headerSwitch, height: M.headerSwitch)) {
                model.toggleLaneLock(lane)
            }
            if let muted = isMuted {
                let empty = isEmptyMusicLane
                MacVideoIconButton(systemImage: muted ? "speaker.slash.fill" : "speaker.wave.2",
                                   label: muted ? String(localized: "Unmute \(lane.switchName)", comment: "Mac Video Studio timeline: lane switch")
                                                : String(localized: "Mute \(lane.switchName)", comment: "Mac Video Studio timeline: lane switch"),
                                   isEnabled: !empty, isOn: muted,
                                   help: empty ? String(localized: "No music in this lane yet", comment: "Mac Video Studio timeline: Mute on an empty music lane") : nil,
                                   size: CGSize(width: M.headerSwitch, height: M.headerSwitch)) {
                    toggleMute()
                }
                .padding(.leading, M.headerSwitchGap)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 6)
        .background(MacTheme.Timeline.emptyLane, in: RoundedRectangle(cornerRadius: M.blockRadius, style: .continuous))
        .opacity(locked ? M.lockedOpacity : 1)
    }

    /// nil where the lane has no sound to switch off (text, captions).
    private var isMuted: Bool? {
        switch lane {
        case .video: model.isVideoTrackMuted
        case .music(let index): model.isMusicLaneMuted(index)
        case .overlay, .captions: nil
        }
    }

    /// An empty music lane: its Mute is there, off (nothing to switch off).
    private var isEmptyMusicLane: Bool {
        guard case .music(let index) = lane else { return false }
        return layout.musicTracks(model.recipe.musicTracks, inLane: index).isEmpty
    }

    private func toggleMute() {
        switch lane {
        case .video: model.toggleVideoTrackMuted()
        case .music(let index): model.toggleMusicLaneMuted(index)
        case .overlay, .captions: break
        }
    }
}

// MARK: The lanes

/// Ruler, lanes, drop row and the playhead over them, in time × pps.
struct MacVideoTimelineCanvas: View {
    @Bindable var model: VideoStudioModel
    let photoLibrary: PhotoLibraryService
    let pointsPerSecond: CGFloat
    let layout: MacTimelineLayout
    /// The x range worth building (the view and one view each side): blocks
    /// outside it are not made, so their pictures are not loaded either.
    let visible: ClosedRange<CGFloat>
    /// Library ids dropped at a seam (FS-18.04 §5f).
    let dropMedia: ([String], Int) -> Void
    /// The seam a dragged clip or dropped media would land on, as a line.
    @State private var insertionBoundary: Int?
    /// The trimmed edge stuck to a cut, marker or the playhead.
    @State private var trimSnapped = false

    private typealias M = MacVideoTimelineMetrics
    private var lanes: [VideoTimelineLane] { layout.lanes }
    /// Points of pointer the edges stick within (8, as iOS's finger).
    private var snapTolerance: Double { Double(M.snapPoints / pointsPerSecond) }

    /// The seam nearest content x (a drop) — ends of the project included.
    private func seam(atX x: CGFloat) -> Int {
        MediaInsertMath.nearestBoundary(to: Double(x / pointsPerSecond), placements: layout.placements).index
    }

    private func seamX(_ boundary: Int) -> CGFloat {
        let placements = layout.placements
        if boundary <= 0 { return 0 }
        if boundary >= placements.count { return CGFloat(placements.last?.end ?? 0) * pointsPerSecond }
        return CGFloat(placements[boundary].start) * pointsPerSecond
    }

    /// Whether the span `start…end` seconds is near enough the view to build.
    private func isNear(_ start: Double, _ end: Double) -> Bool {
        CGFloat(end) * pointsPerSecond >= visible.lowerBound && CGFloat(start) * pointsPerSecond <= visible.upperBound
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MacVideoRuler(model: model, pointsPerSecond: pointsPerSecond, visible: visible)
                .frame(height: M.rulerHeight)
            ForEach(lanes, id: \.self) { lane in
                laneRow(lane)
                    .frame(height: M.height(of: lane))
                    .opacity(model.isLaneLocked(lane) ? M.lockedOpacity : 1)
                    .padding(.top, M.gap(before: lane, in: lanes))
            }
            dropRow.padding(.top, M.laneGap)
        }
        .overlay(alignment: .topLeading) {
            MacVideoPlayhead(model: model, pointsPerSecond: pointsPerSecond)
        }
        // A trim in progress (board `MAC_VideoClipSelected`): its own view, so
        // only the chip follows each mouse move, not the lanes.
        .overlay(alignment: .topLeading) {
            MacTrimRulerChip(model: model, placements: layout.placements, pointsPerSecond: pointsPerSecond, snapped: trimSnapped)
        }
    }

    @ViewBuilder
    private func laneRow(_ lane: VideoTimelineLane) -> some View {
        ZStack(alignment: .topLeading) {
            // A click on the lane's empty ground clears the selection — not
            // on a locked lane, where nothing answers a click.
            Color.clear.contentShape(Rectangle())
                .onTapGesture { if !model.isLaneLocked(lane) { model.clearSelection() } }
                .help(model.isLaneLocked(lane) ? Self.lockedHelp : "")
            if case .music(let index) = lane, layout.musicTracks(model.recipe.musicTracks, inLane: index).isEmpty {
                Text("No music yet", comment: "Mac Video Studio timeline: an empty music lane")
                    .font(.system(size: 11))
                    .foregroundStyle(MacTheme.Editor.dim)
                    .padding(.leading, 8)
                    .frame(maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            switch lane {
            case .video:
                videoLane
                    .onDrop(of: [.plainText], delegate: MacTimelineMediaDrop(
                        isEnabled: !model.isLaneLocked(.video),
                        hover: { x in insertionBoundary = x.map(seam(atX:)) },
                        drop: { ids, x in dropMedia(ids, seam(atX: x)) }))
            case .overlay(let index): overlayLane(index)
            case .music(let index): musicLane(index)
            case .captions: EmptyView()
            }
        }
    }

    static let lockedHelp = String(localized: "This lane is locked. Unlock it in its header to select what is in it.",
                                   comment: "Mac Video Studio timeline: help on a locked lane")

    private var videoLane: some View {
        let placements = layout.placements
        let clips = model.recipe.clips
        // Only the clips near the view are built.
        let near = clips.indices.filter { $0 < placements.count && isNear(placements[$0].start, placements[$0].end) }
        return ZStack(alignment: .topLeading) {
            ForEach(near.map { MacTimelineClipSlot(index: $0, clip: clips[$0]) }, id: \.clip.id) { slot in
                let index = slot.index
                let clip = slot.clip
                if index < placements.count {
                    let placement = placements[index]
                    // A dissolve overlaps two clips: each block runs to the
                    // next one's start, the badge marks the seam (board).
                    let shown = index + 1 < placements.count ? min(placement.duration, placements[index + 1].start - placement.start) : placement.duration
                    let x = CGFloat(placement.start) * pointsPerSecond
                    MacTimelineDragBox(
                        x: x, width: max(2, CGFloat(shown) * pointsPerSecond - 2),
                        isEnabled: !model.isLaneLocked(.video) && !model.isFrameTrimming,
                        move: .init(changed: { dx, _ in
                            // Reorder as the iPad: the dragged clip's centre against the
                            // others' middles, the clip itself left out.
                            insertionBoundary = VideoClipGroupEditing.singleMoveBoundary(
                                clipAt: index, tileWidths: placements.map(\.duration), translation: Double(dx / pointsPerSecond))
                        }, ended: { dx, _ in
                            let boundary = VideoClipGroupEditing.singleMoveBoundary(
                                clipAt: index, tileWidths: placements.map(\.duration), translation: Double(dx / pointsPerSecond))
                            insertionBoundary = nil
                            if model.moveClips([clip.id], toBoundary: boundary) { model.selectClip(clip.id) }
                        }, cancelled: { insertionBoundary = nil }),
                        edge: { edge, dx, phase in
                            // Video: the trim window; photo: its length — one undo step on release.
                            let dt = Double(dx / pointsPerSecond)
                            let trimEdge: VideoEdgeTrimMath.Edge = edge == .leading ? .leading : .trailing
                            switch phase {
                            case .changed:
                                trimSnapped = model.edgeTrim(clip.id, edge: trimEdge, phase: .changed(dt), snapTolerance: snapTolerance).snapped
                            case .ended:
                                trimSnapped = false
                                model.edgeTrim(clip.id, edge: trimEdge, phase: .ended(dt), snapTolerance: snapTolerance)
                            case .cancelled:
                                trimSnapped = false
                                model.edgeTrim(clip.id, edge: trimEdge, phase: .cancelled)
                            }
                        }
                    ) { liveWidth in
                        MacVideoClipBlock(model: model, clip: clip, index: index, photoLibrary: photoLibrary,
                                          width: liveWidth,
                                          visible: (visible.lowerBound - x)...(visible.upperBound - x))
                    }
                }
            }
            // Where a dragged clip or dropped media lands.
            if let insertionBoundary {
                // The timeline's colour: white is the playhead.
                Rectangle().fill(MacTheme.Timeline.selection)
                    .frame(width: M.insertionLine, height: M.videoLaneHeight)
                    .offset(x: seamX(insertionBoundary) - M.insertionLine / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // Keyed by the clip after the seam, so inserting one does not re-key the rest.
            ForEach(near.filter { $0 + 1 < clips.count && $0 < model.recipe.transitions.count }, id: \.self) { index in
                let transition = model.recipe.transitions[index]
                if transition.kind != .none, index + 1 < placements.count {
                    MacVideoTransitionBadge(transition: transition)
                        .offset(x: CGFloat(placements[index + 1].start) * pointsPerSecond - M.transitionBadge / 2 - 1,
                                y: (M.videoLaneHeight - M.transitionBadge) / 2)
                        // It sits over the two clips' edges: the edges' trim handles stay reachable.
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func overlayLane(_ lane: Int) -> some View {
        let total = model.totalDuration
        let shown = model.recipe.overlays.filter {
            (layout.overlayLane[$0.id] ?? 0) == lane && isNear($0.start, $0.start + ($0.duration ?? max(0.1, total - $0.start)))
        }
        return ZStack(alignment: .topLeading) {
            ForEach(shown, id: \.id) { timed in
                let end = timed.start + (timed.duration ?? max(0.1, total - timed.start))
                let locked = model.isLaneLocked(.overlay(lane))
                MacTimelineDragBox(
                    x: CGFloat(timed.start) * pointsPerSecond, width: max(2, CGFloat(end - timed.start) * pointsPerSecond - 2),
                    isEnabled: !locked,
                    move: .init(changed: { _, _ in }, ended: { dx, _ in moveOverlay(timed, end: end, by: dx) }, cancelled: {}),
                    edge: { edge, dx, phase in
                        guard case .ended = phase else { return }
                        trimOverlay(timed, end: end, edge: edge, by: dx)
                    }
                ) { liveWidth in
                    MacVideoOverlayBlock(model: model, timed: timed, end: end, width: liveWidth, isLocked: locked)
                }
            }
        }
    }

    private func musicLane(_ lane: Int) -> some View {
        ZStack(alignment: .topLeading) {
            // Music starting past the end is not heard (export stops there) and not drawn.
            ForEach(layout.musicTracks(model.recipe.musicTracks, inLane: lane)
                .filter { $0.start < model.totalDuration && isNear($0.start, $0.end) }, id: \.id) { track in
                let end = min(track.end, max(track.start, model.totalDuration))
                let locked = model.isLaneLocked(.music(lane))
                let x = CGFloat(track.start) * pointsPerSecond
                MacTimelineDragBox(
                    x: x, width: max(2, CGFloat(end - track.start) * pointsPerSecond - 2),
                    isEnabled: !locked,
                    trailingEnabled: track.sourceDuration != nil,
                    move: .init(changed: { _, _ in }, ended: { dx, _ in moveMusic(track, by: dx) }, cancelled: {}),
                    edge: { edge, dx, phase in
                        guard case .ended = phase else { return }
                        trimMusic(track, edge: edge, by: dx)
                    }
                ) { liveWidth in
                    MacVideoMusicBlock(model: model, track: track, end: end, pointsPerSecond: pointsPerSecond,
                                       width: liveWidth,
                                       samples: model.musicWaveforms[track.id] ?? [],
                                       visible: (visible.lowerBound - x)...(visible.upperBound - x),
                                       isLocked: locked)
                }
            }
        }
    }

    // MARK: Committing drags (one undo step each, snapped as iOS)

    private func moveOverlay(_ timed: TimedOverlay, end: Double, by dx: CGFloat) {
        let wanted = max(0, timed.start + Double(dx / pointsPerSecond))
        let start = min(model.snappedTime(wanted, within: snapTolerance, excluding: timed.start), max(0, model.totalDuration - (end - timed.start)))
        guard abs(start - timed.start) > 0.001 else { return }
        model.pushUndo()
        model.setOverlayTiming(start: start, duration: timed.duration, forOverlay: timed.id)
    }

    private func trimOverlay(_ timed: TimedOverlay, end: Double, edge: MacTimelineEdge, by dx: CGFloat) {
        let dt = Double(dx / pointsPerSecond)
        guard abs(dt) > 0.001 else { return }
        switch edge {
        case .leading:
            let start = min(max(0, model.snappedTime(timed.start + dt, within: snapTolerance, excluding: timed.start)), end - 0.5)
            guard abs(start - timed.start) > 0.001 else { return }
            model.pushUndo()
            // One that runs to the end keeps doing so.
            model.setOverlayTiming(start: start, duration: timed.duration.map { _ in end - start }, forOverlay: timed.id)
        case .trailing:
            let newEnd = max(timed.start + 0.5, model.snappedTime(end + dt, within: snapTolerance, excluding: end))
            guard abs(newEnd - end) > 0.001 else { return }
            model.pushUndo()
            // Dropped on the project's end: it runs to the end again.
            let toEnd = abs(newEnd - model.totalDuration) <= snapTolerance
            model.setOverlayTiming(start: timed.start, duration: toEnd ? nil : newEnd - timed.start, forOverlay: timed.id)
        }
    }

    private func moveMusic(_ track: MusicTrack, by dx: CGFloat) {
        let wanted = max(0, track.start + Double(dx / pointsPerSecond))
        let start = model.snappedTime(wanted, within: snapTolerance, excluding: track.start, includesBeats: !track.beatSnap.isOn)
        guard abs(start - track.start) > 0.001 else { return }
        model.pushUndo()
        model.setMusicStart(start, for: track.id)
    }

    private func trimMusic(_ track: MusicTrack, edge: MacTimelineEdge, by dx: CGFloat) {
        let dt = Double(dx / pointsPerSecond)
        guard abs(dt) > 0.001 else { return }
        switch edge {
        case .leading:
            // Slides the source window and the start together; its own undo step.
            model.trimMusicHead(by: dt, for: track.id)
        case .trailing:
            // The model needs the file's length to cut its end; unknown yet, nothing to do.
            guard let source = track.sourceDuration else { return }
            let end = (track.trimEnd ?? source) + dt
            model.pushUndo()
            model.setMusicTrim(start: track.trimStart, end: end, for: track.id)
        }
    }

    /// Where a drop will add a lane (drops land in row 49c).
    private var dropRow: some View {
        Text("Drop music or a title to add a lane", comment: "Mac Video Studio timeline: the empty row under the lanes")
            .font(.system(size: 12))
            .foregroundStyle(MacTheme.Editor.secondaryText)
            .padding(.leading, 12)
            .frame(maxWidth: .infinity, minHeight: M.dropRowHeight, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: M.blockRadius, style: .continuous)
                .strokeBorder(MacTheme.Timeline.trackBorder, style: StrokeStyle(lineWidth: 1, dash: M.dropDash)))
            .padding(.trailing, 8)
    }
}

/// Seconds every so often, with markers; a click moves the playhead there.
/// The In–Out range on the ruler, as on iOS (FS-12.17b §5): the stretch
/// between In and Out lit, an "I" flag whose left edge is In and an "O"
/// flag whose right edge is Out. Only In: lit to the end; only Out: from 0.
private struct MacVideoInOutFlags: View {
    let range: VideoInOutRange
    let totalDuration: Double
    let pointsPerSecond: CGFloat

    private static let flagSide: CGFloat = 16

    var body: some View {
        if !range.isEmpty {
            GeometryReader { proxy in
                let start = CGFloat(range.inPoint ?? 0) * pointsPerSecond
                let end = CGFloat(range.outPoint ?? totalDuration) * pointsPerSecond
                Rectangle()
                    .fill(MacTheme.Editor.label.opacity(0.14))
                    .frame(width: max(0, end - start), height: proxy.size.height)
                    .offset(x: start)
                    .accessibilityHidden(true)
                if let inPoint = range.inPoint {
                    flag("I", label: VideoStudioCopy.inPointLabel, time: inPoint).offset(x: start)
                }
                if let outPoint = range.outPoint {
                    flag("O", label: VideoStudioCopy.outPointLabel, time: outPoint).offset(x: end - Self.flagSide)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func flag(_ letter: String, label: String, time: Double) -> some View {
        Text(verbatim: letter)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(MacTheme.Editor.background)
            .frame(width: Self.flagSide, height: Self.flagSide)
            .background(MacTheme.Editor.label, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(VideoFrameGrid.hundredths(time))
            .accessibilityAddTraits(.isStaticText)
    }
}

private struct MacVideoRuler: View {
    @Bindable var model: VideoStudioModel
    let pointsPerSecond: CGFloat
    let visible: ClosedRange<CGFloat>

    var body: some View {
        let step = Self.labelStep(pointsPerSecond)
        let total = model.totalDuration
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                // Only the seconds near the view: the canvas is as wide as
                // that part, set at its place in the lanes.
                let from = max(0, visible.lowerBound)
                let to = min(proxy.size.width, visible.upperBound)
                Canvas { context, size in
                    var t = (Double(from / pointsPerSecond) / step).rounded(.down) * step
                    while CGFloat(t) * pointsPerSecond <= from + size.width {
                        let x = CGFloat(t) * pointsPerSecond - from
                        context.fill(Path(CGRect(x: x, y: size.height - MacVideoTimelineMetrics.rulerTick, width: 1, height: MacVideoTimelineMetrics.rulerTick)),
                                     with: .color(MacTheme.Timeline.divider))
                        let label = Text(verbatim: Self.label(t, step: step)).font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(MacTheme.Editor.secondaryText)
                        context.draw(label, at: CGPoint(x: x + 3, y: 0), anchor: .topLeading)
                        t += step
                    }
                }
                .frame(width: max(0, to - from))
                .offset(x: from)
                .accessibilityHidden(true)
                MacVideoInOutFlags(range: model.recipe.inOutRange, totalDuration: total, pointsPerSecond: pointsPerSecond)
                ForEach(model.recipe.markers, id: \.id) { marker in
                    Image(systemName: "bookmark.fill")
                        .resizable()
                        .foregroundStyle(MacTheme.Editor.label)
                        .frame(width: MacVideoTimelineMetrics.marker.width, height: MacVideoTimelineMetrics.marker.height)
                        .offset(x: CGFloat(marker.time) * pointsPerSecond - MacVideoTimelineMetrics.marker.width / 2,
                                y: MacVideoTimelineMetrics.markerTop)
                        .accessibilityLabel(String(localized: "Marker at \(VideoStudioMetrics.captionTime(marker.time))",
                                                   comment: "Mac Video Studio timeline: a marker on the ruler"))
                        .contextMenu {
                            Button(String(localized: "Change Marker Color", comment: "Mac Video Studio timeline: marker menu")) { model.cycleMarkerColor(marker.id) }
                            Button(String(localized: "Remove Marker", comment: "Mac Video Studio timeline: marker menu")) { model.removeMarker(marker.id) }
                        }
                }
            }
            .contentShape(Rectangle())
            // Click or drag on the ruler: the playhead goes there.
            .help(String(localized: "Click or drag to move the playhead · I and O mark In and Out", comment: "Mac Video Studio timeline: help on the ruler"))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !model.isScrubbing { model.beginScrub() }
                    model.scrub(to: min(total, max(0, Double(value.location.x / pointsPerSecond))))
                }
                .onEnded { value in
                    model.endScrub(at: min(total, max(0, Double(value.location.x / pointsPerSecond))))
                })
            // A drag the system took away never ends: the playhead must not
            // stay parked off playback (the time observer skips while scrubbing).
            .onDisappear { if model.isScrubbing { model.endScrub(at: model.currentTime) } }
            .frame(width: proxy.size.width)
        }
    }

    /// A label every 2 s at the board's zoom; wider apart when zoomed out.
    static func labelStep(_ pointsPerSecond: CGFloat) -> Double {
        for step in [0.5, 1, 2, 5, 10, 15, 30, 60] where CGFloat(step) * pointsPerSecond >= 80 { return step }
        return 120
    }

    /// "0:02"; with labels under a second apart, "0:00.5".
    static func label(_ seconds: Double, step: Double) -> String {
        guard step < 1 else {
            let whole = Int(seconds.rounded())
            return String(format: "%d:%02d", whole / 60, whole % 60)
        }
        return VideoStudioMetrics.captionTime(seconds)
    }
}

/// The white line through every lane, with its head on the ruler.
private struct MacVideoPlayhead: View {
    let model: VideoStudioModel
    let pointsPerSecond: CGFloat

    var body: some View {
        let x = CGFloat(model.currentTime) * pointsPerSecond
        let head = MacVideoTimelineMetrics.playheadHead
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2).fill(MacTheme.Timeline.playhead).frame(width: head.width, height: head.height)
            Rectangle().fill(MacTheme.Timeline.playhead).frame(width: 1)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .offset(x: x - head.width / 2, y: -MacVideoTimelineMetrics.playheadRise)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Playhead, \(VideoStudioMetrics.compactTimecode(model.currentTime))",
                                   comment: "Mac Video Studio timeline: the playhead"))
    }
}

// MARK: Blocks

private struct MacVideoClipBlock: View {
    @Bindable var model: VideoStudioModel
    let clip: VideoClip
    let index: Int
    let photoLibrary: PhotoLibraryService
    let width: CGFloat
    /// The part of the block on screen, in its own x.
    let visible: ClosedRange<CGFloat>

    private typealias M = MacVideoTimelineMetrics

    var body: some View {
        let isSelected = model.selectedClipID == clip.id || model.selectedClipIDs.contains(clip.id)
        let name = VideoItemTitle.clipName(clip.kind, index: index)
        ZStack(alignment: .topLeading) {
            MacVideoClipFilmstrip(model: model, assetID: clip.assetID, photoLibrary: photoLibrary, visible: visible)
            HStack(spacing: 4) {
                Image(systemName: clip.kind == .video ? "video" : "photo").font(.system(size: 9))
                Text(verbatim: name).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(MacTheme.Timeline.overPicture, in: RoundedRectangle(cornerRadius: M.chipRadius))
            .padding(6)
            Text(verbatim: String(format: "%.1f s", clip.effectiveDuration))
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(MacTheme.Timeline.overPicture, in: RoundedRectangle(cornerRadius: M.chipRadius))
                .padding(.bottom, M.chipInset)
                .padding(.trailing, M.durationChipTrailing)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(width: width, height: M.videoLaneHeight)
        .clipShape(RoundedRectangle(cornerRadius: M.blockRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: M.blockRadius, style: .continuous)
            .strokeBorder(isSelected ? MacTheme.Timeline.selection : MacTheme.Timeline.trackBorder, lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { if !model.isLaneLocked(.video) { model.selectClip(clip.id) } }
        .help(model.isLaneLocked(.video) ? MacVideoTimelineCanvas.lockedHelp : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(name), \(kindName), \(String(format: "%.1f", clip.effectiveDuration)) seconds",
                                   comment: "Mac Video Studio timeline: a clip, e.g. Clip 1, Photo, 3.0 seconds"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var kindName: String {
        clip.kind == .video ? String(localized: "Video", comment: "Mac Video Studio timeline: a clip's kind")
                            : String(localized: "Photo", comment: "Mac Video Studio timeline: a clip's kind")
    }
}

/// The clip's picture repeated across its block, in one canvas that draws
/// only the tiles on screen. One small decode per clip, kept in a shared
/// cache so a clip scrolled away and back is not decoded again.
private struct MacVideoClipFilmstrip: View {
    let model: VideoStudioModel
    let assetID: String
    let photoLibrary: PhotoLibraryService
    let visible: ClosedRange<CGFloat>
    @State private var picture: CGImage?
    @State private var request: PHImageRequestID?

    var body: some View {
        Group {
            if let picture {
                Canvas { context, size in
                    let tile = max(20, size.height * CGFloat(picture.width) / CGFloat(max(1, picture.height)))
                    let image = context.resolve(Image(decorative: picture, scale: 1))
                    let first = max(0, Int((visible.lowerBound / tile).rounded(.down)))
                    let last = min(Int((size.width / tile).rounded(.up)), Int((visible.upperBound / tile).rounded(.up)))
                    guard first <= last else { return }
                    for index in first...last {
                        context.draw(image, in: CGRect(x: CGFloat(index) * tile, y: 0, width: tile, height: size.height))
                    }
                }
            } else {
                MacTheme.Editor.control
            }
        }
        .task(id: assetID) { await load() }
        .onDisappear {
            if let request { photoLibrary.cancelThumbnailRequest(request) }
            request = nil
        }
    }

    private func load() async {
        if let cached = MacTimelinePictures.shared.picture(assetID) {
            picture = cached
            return
        }
        let side = 160
        let id = assetID
        if let url = model.serverFileURL(for: assetID) {
            let decoded = await Task.detached(priority: .utility) { MacTimelineImageBox(PhotoOriginFile.image(at: url, maxPixelSize: side)) }.value.image
            guard !Task.isCancelled, let decoded else { return }
            MacTimelinePictures.shared.store(decoded, for: id)
            picture = decoded
            return
        }
        guard let asset = await Task.detached(priority: .utility, operation: { MacTimelineAssetBox(PhotoLibraryService.fetchAssets(ids: [id]).first) }).value.asset
        else { return }
        // The final picture, not PhotoKit's blurry first answer; the
        // request is cancelled with the block.
        guard !Task.isCancelled else { return }
        request = photoLibrary.requestThumbnail(for: asset, targetSize: CGSize(width: side, height: side)) { image, delivery in
            guard !delivery.isDegraded, let image else { return }
            let box = MacTimelineNSImageBox(image)
            Task { @MainActor in
                let decoded = await Task.detached(priority: .utility) {
                    MacTimelineImageBox(box.image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                }.value.image
                guard let decoded else { return }
                MacTimelinePictures.shared.store(decoded, for: id)
                picture = decoded
            }
        }
    }
}

/// Timeline pictures by library id, bounded (a few hundred small decodes).
@MainActor
final class MacTimelinePictures {
    /// The timeline's clips.
    static let shared = MacTimelinePictures(limit: 300)
    /// The media browser's grid, apart: scrolling it never evicts the timeline's.
    static let browser = MacTimelinePictures(limit: 400)
    private let cache = NSCache<NSString, MacTimelinePictureBox>()

    init(limit: Int) { cache.countLimit = limit }

    func picture(_ id: String) -> CGImage? { cache.object(forKey: id as NSString)?.image }
    func store(_ image: CGImage, for id: String) { cache.setObject(MacTimelinePictureBox(image), forKey: id as NSString) }
}

final class MacTimelinePictureBox {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

private struct MacTimelineNSImageBox: @unchecked Sendable {
    let image: NSImage
    init(_ image: NSImage) { self.image = image }
}

private struct MacTimelineClipSlot {
    let index: Int
    let clip: VideoClip
}

private struct MacTimelineImageBox: @unchecked Sendable {
    let image: CGImage?
    init(_ image: CGImage?) { self.image = image }
}

/// A fetched asset carried out of the detached fetch; PHAsset is immutable once fetched.
private struct MacTimelineAssetBox: @unchecked Sendable {
    let asset: PHAsset?
    init(_ asset: PHAsset?) { self.asset = asset }
}

private struct MacVideoTransitionBadge: View {
    let transition: VideoBoundaryTransition

    var body: some View {
        Image(systemName: "arrow.left.and.right")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: MacVideoTimelineMetrics.transitionBadge, height: MacVideoTimelineMetrics.transitionBadge)
            .background(MacTheme.Timeline.overPicture, in: RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.chipRadius))
            .overlay(RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.chipRadius).strokeBorder(MacTheme.Timeline.trackBorder))
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Transition, \(transition.kind.displayName), \(String(format: "%.1f", transition.duration)) seconds",
                                       comment: "Mac Video Studio timeline: a transition between two clips"))
    }
}

private struct MacVideoOverlayBlock: View {
    @Bindable var model: VideoStudioModel
    let timed: TimedOverlay
    let end: Double
    let width: CGFloat
    let isLocked: Bool

    var body: some View {
        let isSelected = model.selectedOverlayID == timed.id
        let title = VideoItemTitle.overlay(timed, totalDuration: model.totalDuration).name
        let isText = timed.overlay.kind == .text
        HStack(spacing: 6) {
            Image(systemName: isText ? "textformat" : "face.smiling").font(.system(size: 10, weight: .semibold))
            Text(verbatim: title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(MacTheme.Editor.label)
        .padding(.horizontal, 8)
        .frame(width: width, height: MacVideoTimelineMetrics.overlayLaneHeight, alignment: .leading)
        .background(isSelected ? MacTheme.Timeline.selectionFill : .clear)
        .background(MacTheme.Timeline.textBlock, in: RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.blockRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.blockRadius, style: .continuous)
            .strokeBorder(isSelected ? MacTheme.Timeline.selection : MacTheme.Timeline.trackBorder, lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { if !isLocked { model.selectOverlay(timed.id) } }
        .help(isLocked ? MacVideoTimelineCanvas.lockedHelp : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(isText ? String(localized: "Text", comment: "Mac Video Studio timeline: an item's kind") : String(localized: "Sticker", comment: "Mac Video Studio timeline: an item's kind")), \(title), \(String(format: "%.1f", timed.start)) to \(String(format: "%.1f", end)) seconds",
                                   comment: "Mac Video Studio timeline: a text or sticker, e.g. Text, GOLDEN HOUR, 1.0 to 5.0 seconds"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct MacVideoMusicBlock: View {
    @Bindable var model: VideoStudioModel
    let track: MusicTrack
    let end: Double
    let pointsPerSecond: CGFloat
    let width: CGFloat
    let samples: [Float]
    /// The part of the block on screen, in its own x.
    let visible: ClosedRange<CGFloat>
    let isLocked: Bool

    var body: some View {
        let isSelected = model.selectedMusicID == track.id
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                guard !samples.isEmpty else { return }
                // The samples cover the whole file: draw the part this block plays.
                let source = max(0.001, track.sourceDuration ?? (track.trimStart + track.effectiveDuration))
                let first = Double(samples.count) * min(1, track.trimStart / source)
                let span = Double(samples.count) * min(1, (end - track.start) / source)
                // Bars only where the block is on screen, as one path.
                let bars = max(1, Int(size.width / 3))
                let from = max(0, Int(visible.lowerBound / 3))
                let to = min(bars, Int(visible.upperBound / 3) + 1)
                var path = Path()
                if from < to {
                    for bar in from..<to {
                        let sample = samples[min(samples.count - 1, Int(first + span * Double(bar) / Double(bars)))]
                        let height = max(1, CGFloat(sample) * (size.height - 8))
                        path.addRect(CGRect(x: CGFloat(bar) * 3, y: (size.height - height) / 2, width: 2, height: height))
                    }
                }
                context.fill(path, with: .color(MacTheme.Timeline.wave))
                // Fade in: the line from silence up to full volume.
                let fade = CGFloat(track.fadeIn) * pointsPerSecond
                if fade > 2 {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: size.height))
                    line.addLine(to: CGPoint(x: fade, y: 4))
                    context.stroke(line, with: .color(MacTheme.Timeline.fadeLine), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
            }
            HStack(spacing: 4) {
                Image(systemName: "music.note").font(.system(size: 9, weight: .semibold))
                Text(verbatim: track.displayName).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(MacTheme.Editor.label)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(MacTheme.Timeline.overPicture, in: RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.chipRadius))
            .padding(.leading, CGFloat(track.fadeIn) * pointsPerSecond + 8)
            .padding(.top, 4)
        }
        .frame(width: width, height: MacVideoTimelineMetrics.musicLaneHeight)
        .background(isSelected ? MacTheme.Timeline.selectionFill : .clear)
        .background(MacTheme.Timeline.musicBlock, in: RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.blockRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.blockRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacVideoTimelineMetrics.blockRadius, style: .continuous)
            .strokeBorder(isSelected ? MacTheme.Timeline.selection : MacTheme.Timeline.trackBorder, lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { if !isLocked { model.selectMusic(track.id) } }
        .help(isLocked ? MacVideoTimelineCanvas.lockedHelp : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Music, \(track.displayName), \(String(format: "%.1f", track.start)) to \(String(format: "%.1f", end)) seconds",
                                   comment: "Mac Video Studio timeline: a music item, e.g. Music, Morning Drive, 0.0 to 24.0 seconds"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        // The fade's handle on the block's top edge, its own element (dragging it is row 49c).
        .overlay(alignment: .topLeading) {
            if track.fadeIn > 0 {
                Circle().fill(MacTheme.Timeline.playhead)
                    .frame(width: MacVideoTimelineMetrics.fadeHandle, height: MacVideoTimelineMetrics.fadeHandle)
                    .offset(x: CGFloat(track.fadeIn) * pointsPerSecond - MacVideoTimelineMetrics.fadeHandle / 2, y: 0)
                    .accessibilityElement()
                    .accessibilityLabel(String(localized: "Fade In Handle", comment: "Mac Video Studio timeline: a music item's fade-in"))
                    .accessibilityValue(String(format: "%.1f s", track.fadeIn))
            }
        }
    }
}
