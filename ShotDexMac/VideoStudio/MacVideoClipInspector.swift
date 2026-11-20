import AppKit
import SwiftUI
import ShotDexKit

/// The clip inspector's numbers (board `MAC_VideoClipSelected`, x 1156…1424).
enum MacVideoClipInspectorMetrics {
    static let headerHeight: CGFloat = 36
    static let actionButton = CGSize(width: 48, height: 28)
    static let actionGap: CGFloat = 7
    static let blockGap: CGFloat = 6
    static let sectionHeader: CGFloat = 22
    static let row: CGFloat = 26
    static let labelColumn: CGFloat = 64
    static let presetHeight: CGFloat = 22
    /// Volume's row: disc 22, 10, "Volume" in 56 (board x 1156…1244).
    static let muteGap: CGFloat = 10
    static let volumeLabel: CGFloat = 56
    static let discardButton = CGSize(width: 28, height: 28)
}

/// A selected clip's inspector (FS-18.04 §5h, board `MAC_VideoClipSelected`):
/// its name and what it is, ↺ Discard Changes, the clip's actions (Split ·
/// Freeze Frame · Duplicate · Replace… · Delete Clip), then Clip · Look ·
/// Color. Clip holds the shared panel's sections in the shared order
/// (`VideoClipPanelSections`): a video Speed · Volume · Fade · Motion, a still
/// Duration · Fade · Motion.
struct MacVideoClipInspector<LookBlock: View>: View {
    @Bindable var model: VideoStudioModel
    let clip: VideoClip
    @ViewBuilder let lookBlock: () -> LookBlock

    enum Tab: String, CaseIterable, Identifiable {
        case clip, look, color
        var id: String { rawValue }
        var title: String {
            switch self {
            case .clip: String(localized: "Clip", comment: "Mac Video Studio clip inspector tab")
            case .look: String(localized: "Look", comment: "Mac Video Studio clip inspector tab")
            case .color: String(localized: "Color", comment: "Mac Video Studio clip inspector tab")
            }
        }
    }

    @State private var otherTab: Tab = .clip

    private typealias M = MacVideoClipInspectorMetrics

    /// Look is the model's: the clip's Look block writes this clip only
    /// while `.look` is the open command (FS-12.06c §3).
    private var tab: Binding<Tab> {
        Binding(
            get: { model.activeItemCommand == .look ? .look : otherTab },
            set: { newTab in
                let wantsLook = newTab == .look
                if wantsLook != (model.activeItemCommand == .look) { model.toggleItemSection(.look) }
                if !wantsLook { otherTab = newTab }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: M.blockGap) {
            header
            // Its own view: only the action row reads the playhead, so
            // playback redraws five buttons, not the whole inspector.
            MacVideoClipActions(model: model, clip: clip, isLocked: isLocked)
            MacVideoSegments(options: Tab.allCases, selection: tab, title: \.title)
                .padding(.top, 6)
            switch tab.wrappedValue {
            case .clip: clipSections
            // Locked lane or an open frame trim: the trim's ✓ would put
            // the clip back as it began, look included.
            case .look: lookBlock().padding(.top, 4).disabled(isLocked)
            case .color:
                Text("A clip’s own color adjustments come to the Mac in a later build. Look sets this clip’s look now.",
                     comment: "Mac Video Studio clip inspector: the Color tab is not built yet")
                    .font(.system(size: 12))
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .padding(.top, 8)
    }

    // MARK: Header and actions

    private var title: VideoItemTitle.Lines? { model.selectionTitle }

    /// The clip's changes since it was selected: ↺ puts them all back
    /// (the iPad's ✕, FS-12.04 §5) and leaves nothing selected.
    private var hasChanges: Bool {
        guard let session = model.session else { return false }
        return session.startRecipe != model.recipe
    }

    private var header: some View {
        let title = self.title
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title?.name ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.label)
                    .lineLimit(1)
                if let detail = title?.detail {
                    Text(verbatim: detail)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            MacVideoIconButton(systemImage: "arrow.uturn.backward",
                               label: String(localized: "Discard Changes to \(title?.name ?? "")", comment: "Mac Video Studio clip inspector: put the clip back as it was when selected"),
                               isEnabled: hasChanges && !model.isFrameTrimming,
                               help: model.isFrameTrimming ? String(localized: "Finish or cancel the frame trim first", comment: "Mac Video Studio clip inspector: Discard off during a frame trim")
                                   : hasChanges ? String(localized: "Put \(title?.name ?? "") back as it was when you selected it, and deselect it", comment: "Mac Video Studio clip inspector: what Discard does")
                                   : String(localized: "Nothing changed since you selected this clip", comment: "Mac Video Studio clip inspector: Discard off"),
                               tint: MacTheme.Editor.secondaryText, size: M.discardButton) {
                model.cancelSession()
            }
        }
        .frame(minHeight: M.headerHeight)
    }

    private var isLocked: Bool { model.isLaneLocked(.video) || model.isFrameTrimming }

    // MARK: Clip tab

    @ViewBuilder
    private var clipSections: some View {
        ForEach(VideoClipPanelSections.sections(for: clip.kind), id: \.self) { section in
            switch section {
            case .speed: speed
            case .volume: volume
            case .duration: duration
            case .fade: fade
            case .motion: motion
            }
        }
        .disabled(isLocked)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(MacTheme.Editor.secondaryText)
            .frame(height: M.sectionHeader, alignment: .bottom)
            .accessibilityAddTraits(.isHeader)
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: M.blockGap) {
            sectionHeader(String(localized: "Timing", comment: "Mac Video Studio clip inspector: section over Speed"))
            MacVideoSliderRow(label: String(localized: "Speed", comment: "Mac Video Studio clip inspector"),
                              labelWidth: M.labelColumn,
                              value: Binding(get: { clip.speed }, set: { value in
                                  let rounded = (value * 20).rounded() / 20
                                  if abs(rounded - clip.speed) > 0.001 { model.setSpeed(rounded, for: clip.id) }
                              }),
                              range: VideoClip.speedRange, reset: 1,
                              display: { $0.formatted(.number.precision(.fractionLength(1))) + "×" },
                              begin: model.beginUndoGroup, end: model.endUndoGroup,
                              parse: { Double($0) }, height: M.row, isQuiet: true)
            MacVideoSegments(options: VideoClipPanelSections.speedPresets.map(SpeedPreset.init),
                             selection: Binding(
                                get: { SpeedPreset(value: VideoClipPanelSections.speedPresets.first { abs($0 - clip.speed) < 0.001 } ?? -1) },
                                set: { preset in
                                    guard abs(clip.speed - preset.value) > 0.001 else { return }
                                    model.pushUndo()
                                    model.setSpeed(preset.value, for: clip.id)
                                }),
                             title: \.title, height: M.presetHeight)
                .padding(.leading, M.labelColumn + 8)
                .accessibilityLabel(String(localized: "Speed Presets", comment: "Mac Video Studio clip inspector"))
        }
    }

    private var volume: some View {
        VStack(alignment: .leading, spacing: M.blockGap) {
            sectionHeader(String(localized: "Audio", comment: "Mac Video Studio clip inspector: section over Volume"))
            HStack(spacing: M.muteGap) {
                Button { model.toggleClipMuted(clip.id) } label: {
                    Image(systemName: clip.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .frame(width: MacVideoInspectorMetrics.muteDisc, height: MacVideoInspectorMetrics.muteDisc)
                        .background(MacTheme.Editor.fill, in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(MacTheme.Editor.label)
                .help(clip.isMuted ? String(localized: "Unmute this clip", comment: "Mac Video Studio clip inspector")
                                   : String(localized: "Mute this clip", comment: "Mac Video Studio clip inspector"))
                .accessibilityLabel(clip.isMuted ? String(localized: "Unmute", comment: "Mac Video Studio clip inspector")
                                                 : String(localized: "Mute", comment: "Mac Video Studio clip inspector"))
                MacVideoSliderRow(label: String(localized: "Volume", comment: "Mac Video Studio clip inspector"),
                                  labelWidth: M.volumeLabel,
                                  value: Binding(get: { clip.volume }, set: { model.setClipVolume($0, for: clip.id) }),
                                  range: 0...1, reset: 1, display: { "\(Int(($0 * 100).rounded()))" },
                                  begin: model.beginUndoGroup, end: model.endUndoGroup, height: M.row, isQuiet: true)
                    .opacity(clip.isMuted ? 0.5 : 1)
            }
        }
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: M.blockGap) {
            sectionHeader(String(localized: "Timing", comment: "Mac Video Studio clip inspector: section over Duration"))
            MacVideoSliderRow(label: String(localized: "Duration", comment: "Mac Video Studio clip inspector: how long a still stays on screen"),
                              labelWidth: M.labelColumn,
                              value: Binding(get: { clip.photoDuration }, set: { model.setPhotoDuration(($0 * 10).rounded() / 10, for: clip.id) }),
                              range: VideoClip.photoDurationRange, reset: VideoClip.defaultPhotoDuration,
                              display: Self.seconds,
                              begin: model.beginUndoGroup, end: model.endUndoGroup,
                              parse: { Double($0) }, height: M.row, isQuiet: true)
        }
    }

    private var fade: some View {
        let limit = max(0.1, clip.maximumFade())
        return VStack(alignment: .leading, spacing: M.blockGap) {
            sectionHeader(String(localized: "Fade", comment: "Mac Video Studio clip inspector: section over Fade In and Fade Out"))
            MacVideoSliderRow(label: String(localized: "Fade In", comment: "Mac Video Studio clip inspector"),
                              labelWidth: M.labelColumn,
                              value: Binding(get: { clip.fadeIn }, set: { model.setFade($0, at: .start, for: clip.id) }),
                              range: 0...limit, reset: 0, display: Self.seconds,
                              begin: model.beginUndoGroup, end: model.endUndoGroup, parse: { Double($0) }, height: M.row, isQuiet: true)
            MacVideoSliderRow(label: String(localized: "Fade Out", comment: "Mac Video Studio clip inspector"),
                              labelWidth: M.labelColumn,
                              value: Binding(get: { clip.fadeOut }, set: { model.setFade($0, at: .end, for: clip.id) }),
                              range: 0...limit, reset: 0, display: Self.seconds,
                              begin: model.beginUndoGroup, end: model.endUndoGroup, parse: { Double($0) }, height: M.row, isQuiet: true)
        }
    }

    private var motion: some View {
        VStack(alignment: .leading, spacing: M.blockGap) {
            sectionHeader(String(localized: "Motion", comment: "Mac Video Studio clip inspector: section over the clip's motion effect"))
            // Board: a 28-tall pop-up on the panel's fill, label white —
            // the browser's Source pop-up, not the system's accent one.
            Menu {
                ForEach(VideoClipPanelSections.motionOptions) { effect in
                    Button {
                        guard effect != clip.effect else { return }
                        model.setEffect(effect, for: clip.id)
                    } label: {
                        if effect == clip.effect {
                            Label(effect.displayName, systemImage: "checkmark")
                        } else {
                            Text(verbatim: effect.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: clip.effect.displayName).font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                }
                .foregroundStyle(MacTheme.Editor.label)
                .padding(.leading, 10)
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, minHeight: MacVideoInspectorMetrics.buttonHeight)
                .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(String(localized: "Motion: \(clip.effect.displayName)", comment: "Mac Video Studio clip inspector: the motion pop-up"))
        }
    }

    private static func seconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + " s"
    }
}

/// One of Speed's preset segments: 0.5× · 1× · 2× · 4×.
private struct SpeedPreset: Hashable, Identifiable {
    let value: Double
    var id: Double { value }
    var title: String { value.formatted(.number.precision(.fractionLength(0...1))) + "×" }
}

/// The clip's actions (board: five 48×28 buttons). Split and Freeze act on
/// the clip under the playhead (FS-12.03b §2), so they are on only while
/// that is this clip; the row reads the playhead, the inspector does not.
private struct MacVideoClipActions: View {
    @Bindable var model: VideoStudioModel
    let clip: VideoClip
    let isLocked: Bool

    private typealias M = MacVideoClipInspectorMetrics

    var body: some View {
        // One placement pass per redraw (the playhead ticks ~30×/s).
        let placements = model.clipPlacements
        let index = model.recipe.clips.firstIndex { $0.id == clip.id }
        let isUnderPlayhead = index != nil && VideoTimelineMath.clipIndex(at: model.currentTime, placements: placements) == index
        let canSplit = !isLocked && isUnderPlayhead && model.isItemCommandEnabled(.split)
            && index.map { $0 < placements.count && VideoSplitMath.split(clip, atLocalTime: model.currentTime - placements[$0].start) != nil } == true
        let lockReason = model.isFrameTrimming
            ? String(localized: "Finish or cancel the frame trim first", comment: "Mac Video Studio clip inspector: Discard off during a frame trim")
            : String(localized: "The video lane is locked", comment: "Mac Video Studio clip inspector: an action off on a locked lane")
        let notUnderPlayhead = String(localized: "Move the playhead into this clip", comment: "Mac Video Studio clip inspector: Split or Freeze off while the playhead is on another clip")
        HStack(spacing: M.actionGap) {
            action("scissors", String(localized: "Split at Playhead", comment: "Mac Video Studio clip inspector"),
                   isEnabled: canSplit, help: canSplit ? nil : isLocked ? lockReason : notUnderPlayhead, shortcut: .split) { model.splitClipUnderPlayhead() }
            action("snowflake", String(localized: "Freeze Frame", comment: "Mac Video Studio clip inspector"),
                   isEnabled: clip.kind == .video && !isLocked && isUnderPlayhead && model.isItemCommandEnabled(.freeze),
                   help: clip.kind != .video ? String(localized: "Freeze Frame holds a frame of a video clip", comment: "Mac Video Studio timeline: Freeze Frame off on a photo")
                       : isLocked ? lockReason : isUnderPlayhead ? nil : notUnderPlayhead) {
                model.freezeUnderPlayhead()
            }
            action("plus.square.on.square", String(localized: "Duplicate", comment: "Mac Video Studio clip inspector"),
                   isEnabled: !isLocked, help: isLocked ? lockReason : nil) { model.duplicateSelectedClip() }
            // Replace needs a picker over the library; the media browser's
            // drag is the Mac's way in — wired with row 53's browser work.
            action("arrow.left.arrow.right", String(localized: "Replace…", comment: "Mac Video Studio clip inspector"),
                   isEnabled: false,
                   help: String(localized: "Replace comes in a later build — for now delete the clip and drag a new one in from Media", comment: "Mac Video Studio clip inspector: Replace off")) {}
            action("trash", String(localized: "Delete Clip", comment: "Mac Video Studio clip inspector"),
                   isEnabled: !isLocked && model.isItemCommandEnabled(.delete),
                   help: isLocked ? lockReason
                       : model.recipe.clips.count <= 1 ? String(localized: "A video needs at least one clip", comment: "Mac Video Studio timeline: Delete off on the last clip") : nil,
                   tint: MacTheme.Timeline.destructive) { model.deleteClip(clip.id) }
        }
    }

    private func action(_ symbol: String, _ label: String, isEnabled: Bool, help: String? = nil,
                        shortcut: VideoShortcut? = nil, tint: Color? = nil, perform: @escaping () -> Void) -> some View {
        MacVideoIconButton(systemImage: symbol, label: label, isEnabled: isEnabled, help: help, shortcut: shortcut,
                           tint: tint, size: M.actionButton, action: perform)
            .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
    }
}
