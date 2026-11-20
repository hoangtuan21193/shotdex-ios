import AppKit
import SwiftUI
import ShotDexKit

/// The inspector's numbers (board `MAC_VideoStudio`, x 1140…1440, content
/// from x 1157, 267 wide).
enum MacVideoInspectorMetrics {
    static let horizontalInset: CGFloat = 17
    static let topInset: CGFloat = 5
    static let segmentHeight: CGFloat = 28
    static let tileColumns = 3
    static let tileGap: CGFloat = 8
    static let tileHeight: CGFloat = 52
    static let tileLabelGap: CGFloat = 4
    static let tileRowGap: CGFloat = 10
    /// Two tile rows (52 + 5 + 14 label) and the gap between them (board y 142…291).
    static let tileRowsHeight: CGFloat = 2 * (52 + 4 + 14) + 10
    static let rowHeight: CGFloat = 28
    static let labelColumn: CGFloat = 64
    static let sliderLabel: CGFloat = 74
    /// "Video Sound" after the mute disc (board x 1189…1277).
    static let videoSoundLabel: CGFloat = 82
    static let valueWidth: CGFloat = 44
    static let muteDisc: CGFloat = 22
    static let titleGap: CGFloat = 0
    /// Title block to the shelves (board y 81.5 → 104).
    static let shelvesTop: CGFloat = 4
    static let blockTop: CGFloat = 12
    static let bottomInset: CGFloat = 16
    static let sectionGap: CGFloat = 22
    static let buttonHeight: CGFloat = 28
    /// Tiles render the frame under the playhead at this side, ×2 for Retina.
    static let tileRenderSide: CGFloat = 90
}

/// The inspector (FS-18.04 §5d). With nothing selected: the whole video's
/// Look and the Project summary. An item selected shows its own inspector
/// (rows 50, 51) — until then a line says so.
struct MacVideoInspector: View {
    @Bindable var model: VideoStudioModel
    let looks: LookPresetStore
    let luts: ImportedLUTStore
    let thumbnails: VideoLookThumbnails
    @Environment(MacDependencies.self) private var dependencies

    private typealias M = MacVideoInspectorMetrics

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if model.inspectorTarget == .none {
                    MacVideoLookBlock(model: model, looks: looks, luts: luts, thumbnails: thumbnails)
                    MacVideoProjectBlock(model: model)
                        .padding(.top, M.sectionGap)
                } else if model.inspectorTarget == .clip, let clip = model.selectedClip {
                    MacVideoClipInspector(model: model, clip: clip) {
                        MacVideoLookBlock(model: model, looks: looks, luts: luts, thumbnails: thumbnails, isClip: true)
                    }
                    // A new clip starts on its Clip tab.
                    .id(clip.id)
                } else if model.inspectorTarget == .text, let timed = model.selectedTimedOverlay {
                    MacVideoTextInspector(model: model, timed: timed)
                        .id(timed.id)
                } else {
                    selectionStandIn
                }
            }
            .padding(.horizontal, M.horizontalInset)
            .padding(.top, M.topInset)
            .padding(.bottom, M.bottomInset)
        }
        .scrollIndicators(.automatic)
        .background(MacTheme.Editor.background)
    }

    /// Something is selected: its name, and that its inspector comes later.
    private var selectionStandIn: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: model.selectionTitle?.name ?? "")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(MacTheme.Editor.label)
            if let detail = model.selectionTitle?.detail {
                Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(MacTheme.Editor.secondaryText)
            }
            Text(MacVideoStudioTopBar.laterHelp)
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.Editor.dim)
                .padding(.top, 12)
            Text("Click an empty part of the timeline to see the whole video’s Look again.",
                 comment: "Mac Video Studio inspector: how to get back to the whole-video Look")
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.Editor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 10)
    }
}

// MARK: Look

/// Look · Whole video (FS-12.06c §2–§6): Presets · My Looks · LUTs, the
/// tiles of the shelf on the frame under the playhead, Amount, Reset.
struct MacVideoLookBlock: View {
    @Bindable var model: VideoStudioModel
    let looks: LookPresetStore
    let luts: ImportedLUTStore
    let thumbnails: VideoLookThumbnails
    /// The selected clip's own look (Clip › Look): no title of its own —
    /// the clip's header is above — and ↺ hands the clip back to the
    /// whole video's look.
    var isClip = false
    @Environment(MacDependencies.self) private var dependencies

    private typealias M = MacVideoInspectorMetrics

    var body: some View {
        let tiles = VideoLookTile.tiles(shelf: model.lookShelf, includesOriginal: true, looks: looks, luts: luts)
        VStack(alignment: .leading, spacing: 0) {
            if isClip {
                HStack {
                    Text(model.lookSlot == nil
                         ? String(localized: "Follows the whole video’s look", comment: "Mac Video Studio clip inspector: the clip has no look of its own")
                         : String(localized: "This clip’s own look", comment: "Mac Video Studio clip inspector: the clip has its own look"))
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                    Spacer()
                    MacVideoIconButton(systemImage: "arrow.uturn.backward",
                                       label: String(localized: "Use Video Look", comment: "Mac Video Studio clip inspector: drop the clip's own look"),
                                       isEnabled: model.lookSlot != nil) { model.useVideoLook() }
                }
            } else {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: M.titleGap) {
                    Text("Look", comment: "Mac Video Studio inspector: section title")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(MacTheme.Editor.label)
                    Text("Whole video", comment: "Mac Video Studio inspector: the Look applies to every clip")
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                }
                Spacer()
                MacVideoIconButton(systemImage: "arrow.uturn.backward",
                                   label: String(localized: "Reset Look", comment: "Mac Video Studio inspector: back to no look"),
                                   // Original on All Clips also clears clips' own looks — said.
                                   isEnabled: model.recipe.look != nil || model.recipe.clips.contains { $0.look != nil },
                                   help: model.recipe.clips.contains { $0.look != nil }
                                       ? String(localized: "Reset Look — also clears looks set on single clips", comment: "Mac Video Studio inspector: Reset Look help when clips have their own looks")
                                       : nil) {
                    model.chooseLook(VideoLook.original.source)
                }
            }
            }
            MacVideoSegments(options: EditorPresetSource.allCases, selection: $model.lookShelf, title: \.title)
                .padding(.top, M.shelvesTop)
            if tiles.count <= 1, model.lookShelf != .presets {
                Text(model.lookShelf == .myLooks
                     ? String(localized: "Looks you save in the photo editor show here: edit a photo, then Presets › Save Look.", comment: "Mac Video Studio inspector: empty My Looks")
                     : String(localized: "No LUTs on this Mac yet. Importing LUTs comes to the Mac in a later build.", comment: "Mac Video Studio inspector: empty LUTs (no LUT import on the Mac yet)"))
                    .font(.system(size: 12))
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .padding(.top, 8)
            }
            // Two rows in view (FS-12.06c §3: a 3×2 grid); the rest scroll
            // inside it, so the Project block stays on screen.
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: M.tileGap), count: M.tileColumns), spacing: M.tileRowGap) {
                    ForEach(tiles) { tile in
                        MacVideoLookTileView(tile: tile, model: model, thumbnails: thumbnails)
                    }
                }
            }
            // No scroller beside the tiles: it would take their width (the wheel and trackpad still scroll).
            .scrollIndicators(.never)
            .frame(height: M.tileRowsHeight)
            .padding(.top, M.blockTop)
            if VideoLookEditing.showsAmount(model.lookSlot) {
                MacVideoSliderRow(label: String(localized: "Amount", comment: "Mac Video Studio inspector: how strong the look is"),
                                  value: Binding(get: { model.lookSlot?.amount ?? 1 }, set: { model.setLookAmount($0) }),
                                  range: 0...1, reset: 1, display: { "\(Int(($0 * 100).rounded()))" },
                                  begin: model.beginUndoGroup, end: model.endUndoGroup)
                    .padding(.top, 10)
            }
        }
        // The tiles show the frame under the playhead; a new clip there
        // draws them again. A view of its own reads the playhead, so the
        // grid is not rebuilt 30 times a second.
        .background(MacVideoLookThumbnailDriver(model: model, thumbnails: thumbnails,
                                                looks: tiles.map { (id: $0.id, look: $0.look) }))
        .onChange(of: model.lookShelf) {
            thumbnails.request(VideoLookTile.tiles(shelf: model.lookShelf, includesOriginal: true, looks: looks, luts: luts)
                .map { (id: $0.id, look: $0.look) })
        }
    }
}

/// Follows the clip under the playhead for the tiles' base frame.
private struct MacVideoLookThumbnailDriver: View {
    let model: VideoStudioModel
    let thumbnails: VideoLookThumbnails
    let looks: [(id: String, look: VideoLook)]
    @Environment(MacDependencies.self) private var dependencies

    var body: some View {
        Color.clear
            .task(id: model.clipIndexUnderPlayhead) {
                thumbnails.refresh(for: model, photoLibrary: dependencies.photoLibrary, cell: MacVideoInspectorMetrics.tileRenderSide)
                thumbnails.request(looks)
            }
            .accessibilityHidden(true)
    }
}

private struct MacVideoLookTileView: View {
    let tile: VideoLookTile
    @Bindable var model: VideoStudioModel
    /// Read here, not by the block: a tile landing redraws only its tile.
    let thumbnails: VideoLookThumbnails

    private typealias M = MacVideoInspectorMetrics

    var body: some View {
        let chosen = tile.isChosen(in: model.lookSlot)
        let name = tile.name(model.presetName)
        let image = thumbnails.images[tile.id]
        Button { model.chooseLook(tile.look.source) } label: {
            VStack(spacing: M.tileLabelGap) {
                ZStack {
                    if let image {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        // The look's two tones until its picture is drawn.
                        LinearGradient(colors: tile.swatch.map { Color(red: $0.red, green: $0.green, blue: $0.blue) },
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
                .frame(height: M.tileHeight)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: MacTheme.Editor.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: MacTheme.Editor.cardRadius, style: .continuous)
                    // Tier D presets: a white ring (MAC_STYLE "Selection rule").
                    .strokeBorder(chosen ? MacTheme.Timeline.itemRing : MacTheme.Editor.thumbnailStroke, lineWidth: chosen ? 2 : 1))
                Text(verbatim: name)
                    .font(.system(size: 11, weight: chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? MacTheme.Editor.label : MacTheme.Editor.secondaryText)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Look: \(name)", comment: "Mac Video Studio inspector: a look tile"))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: Project

/// Project (FS-12.10): the clips' own sound for the whole video, and what
/// the export will be.
struct MacVideoProjectBlock: View {
    @Bindable var model: VideoStudioModel

    private typealias M = MacVideoInspectorMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Project", comment: "Mac Video Studio inspector: section title")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(MacTheme.Editor.secondaryText)
            HStack(spacing: 6) {
                Button { model.toggleVideoTrackMuted() } label: {
                    Image(systemName: model.isVideoTrackMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11))
                        .frame(width: M.muteDisc, height: M.muteDisc)
                        .background(MacTheme.Editor.control, in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(MacTheme.Editor.label)
                .accessibilityLabel(model.isVideoTrackMuted
                                    ? String(localized: "Unmute Video Sound", comment: "Mac Video Studio inspector")
                                    : String(localized: "Mute Video Sound", comment: "Mac Video Studio inspector"))
                MacVideoSliderRow(label: String(localized: "Video Sound", comment: "Mac Video Studio inspector: the clips' own audio level for the whole project"),
                                  labelWidth: M.videoSoundLabel,
                                  value: Binding(get: { model.recipe.videoVolume }, set: { model.setVideoVolume($0) }),
                                  range: 0...1, reset: 1, display: { "\(Int(($0 * 100).rounded()))" },
                                  begin: model.beginUndoGroup, end: model.endUndoGroup)
            }
            .padding(.top, 10)
            Text(verbatim: VideoStudioCopy.videoSoundCaption + ".")
                .font(.system(size: 11))
                .foregroundStyle(MacTheme.Editor.secondaryText)
                .padding(.leading, M.muteDisc + 6)
            VStack(alignment: .leading, spacing: 0) {
                infoRow(String(localized: "Ratio", comment: "Mac Video Studio inspector: the frame's shape"), VideoStudioCopy.frameLabel(model.recipe))
                infoRow(String(localized: "Size", comment: "Mac Video Studio inspector: the export's pixels and frame rate"),
                        "\(sizeText) · \(model.recipe.frameRate.rawValue) fps")
                infoRow(String(localized: "Codec", comment: "Mac Video Studio inspector: the export's codec and estimated size"),
                        "\(model.recipe.codec.displayName) · \(estimate)")
            }
            .padding(.top, 10)
            Button { NotificationCenter.default.post(name: .macVideoOpenExport, object: MacVideoExportSheet.Mode.settings.rawValue) } label: {
                Label(String(localized: "Video Settings…", comment: "Mac Video Studio inspector: opens Video Settings"), systemImage: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: M.buttonHeight)
                    .background(MacTheme.Editor.fill, in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(MacTheme.Editor.label)
            .disabled(model.isExportBusy || model.frameTrim != nil)
            .padding(.top, 8)
        }
    }

    private var sizeText: String {
        let size = model.recipe.canvasSize()
        return "\(Int(size.width))×\(Int(size.height))"
    }

    private var estimate: String {
        VideoExportEstimate.label(VideoExportEstimate.bytes(for: model.recipe, duration: model.totalDuration))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: label).foregroundStyle(MacTheme.Editor.secondaryText).frame(width: M.labelColumn, alignment: .leading)
            Text(verbatim: value).foregroundStyle(MacTheme.Editor.label).monospacedDigit()
        }
        .font(.system(size: 13))
        .frame(height: M.rowHeight)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Controls

/// Tier D's segmented control: a track with the chosen segment raised in
/// `segOn` grey (never the system's accent).
struct MacVideoSegments<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: KeyPath<Option, String>
    /// The whole control's height: 28, or 22 for a row of presets under a
    /// slider (Speed's 0.5× · 1× · 2× · 4×, board `MAC_VideoClipSelected`).
    var height: CGFloat = MacVideoInspectorMetrics.segmentHeight
    private var isCompact: Bool { height < MacVideoInspectorMetrics.segmentHeight }
    /// An option that cannot be chosen now: dimmed, and its click does nothing.
    var isDisabled: (Option) -> Bool = { _ in false }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                Button { selection = option } label: {
                    Text(verbatim: option[keyPath: title])
                        .font(.system(size: isCompact ? 11 : 12, weight: selection == option ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: height - 4)
                        .background(selection == option ? MacTheme.Editor.segmentOn : .clear,
                                    in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isDisabled(option) ? MacTheme.Editor.dim : MacTheme.Editor.label)
                .disabled(isDisabled(option))
                .accessibilityAddTraits(selection == option ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(MacTheme.Editor.segmentTrack, in: RoundedRectangle(cornerRadius: MacTheme.Editor.segmentRadius + 2, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// "Amount ——●—— 70": a label, a slider and its value; one drag is one undo step.
struct MacVideoSliderRow: View {
    let label: String
    var labelWidth: CGFloat = MacVideoInspectorMetrics.sliderLabel
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// What a double-click puts back.
    let reset: Double
    let display: (Double) -> String
    let begin: () -> Void
    let end: () -> Void
    /// A typed value in the row's own unit: percent by default ("70" is
    /// 0.70), the number itself for Speed ("1.5") or seconds ("0.5 s").
    var parse: (String) -> Double? = { text in Double(text).map { $0 / 100 } }
    /// 28 in the whole-video inspector; the clip inspector's rows are 26.
    var height: CGFloat = MacVideoInspectorMetrics.rowHeight
    /// The item inspectors' rows (boards `MAC_VideoClipSelected`,
    /// `MAC_VideoText`): label in `label2`, 10 between the parts.
    var isQuiet = false
    /// A drag in progress: its undo group is closed if the row goes away
    /// mid-drag (inspector hidden, an item selected), or every later edit
    /// would land in it.
    @State private var isDragging = false

    var body: some View {
        HStack(spacing: isQuiet ? 10 : 8) {
            Text(verbatim: label)
                .font(.system(size: 13))
                .foregroundStyle(isQuiet ? MacTheme.Editor.secondaryText : MacTheme.Editor.label)
                .lineLimit(1)
                .frame(width: labelWidth, alignment: .leading)
            // The Mac editor's tier-D slider (grey rail, white fill and knob),
            // not the system's accent one.
            MacEditorSlider(value: value, range: range, isBipolar: false,
                            begin: { isDragging = true; begin() }, change: { value = $0 },
                            end: { isDragging = false; end() },
                            reset: { begin(); value = reset; end() })
            .help(String(localized: "Drag to adjust · double-click to reset", comment: "Mac Video Studio inspector: slider help"))
            .accessibilityLabel(label)
            .accessibilityValue(display(value))
            // The value takes typing, as the photo editor's does (0–100).
            MacEditorNumberField(text: display(value)) { text in
                let cleaned = text.trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "×xs ").union(.whitespaces))
                guard let typed = parse(cleaned) else { return }
                begin()
                value = min(range.upperBound, max(range.lowerBound, typed))
                end()
            }
            .frame(width: MacVideoInspectorMetrics.valueWidth)
            .accessibilityLabel(String(localized: "\(label) value", comment: "Mac Video Studio inspector: a slider's number field"))
        }
        .frame(height: height)
        .onDisappear { if isDragging { isDragging = false; end() } }
    }
}
