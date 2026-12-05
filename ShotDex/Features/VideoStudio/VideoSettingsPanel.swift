import Photos
import SwiftUI
import ShotDexKit

/// Video Settings (FS-12.10 §4): the frame's ratio, how clips sit in it,
/// what shows around them, and what the export writes — every change
/// applied at once and one undo step, so there is a Done and no ✕.
///
/// One content for every place it opens: the phone's panel, the iPad's
/// popover, the Duo's column and cover panel — inset 16 (14 on the Duo
/// cover), and the Duo drops the length from the second line.
struct VideoSettingsPanel: View {
    @Environment(\.theme) private var theme
    @Bindable var model: VideoStudioModel
    @Environment(\.videoMediaGrid) private var window
    /// 16 at the edges; 14 on the Duo cover.
    private var inset: CGFloat { window == .cover ? 14 : 16 }
    /// The Duo drops the length from the second line (FS-12.10 §4).
    private var showsLength: Bool { window != .cover && window != .duoColumn }
    /// Done when the panel is not the open tool — the iPad's popover.
    var onDone: (() -> Void)?
    /// The iPad's popover is a form (FS-12.10 §3, board ES_IL_ExportSettings):
    /// labels on the left, controls in 264 on the right, Ratio a pop-up.
    var isForm = false
    @Environment(\.openURL) private var openURL
    /// Whether the Image background's photo can still be read.
    @State private var isBackgroundImageMissing = false

    var body: some View {
        if model.mediaPickPurpose == .backgroundImage {
            // Image → Choose…: Media in single-pick mode, photos only, in
            // the panel's place (FS-12.10 §5).
            VideoMediaPanel(model: model)
        } else if isForm {
            form
        } else {
            settings
        }
    }

    /// The missing-LUT line, tapped (FS-12.06c §6): Video Settings closes,
    /// keeping what it changed, and the Look that lost its LUT opens.
    private func showMissingLUTLook() {
        onDone?()
        model.showMissingLUTLook()
    }

    // MARK: iPad form (FS-12.10 §3)

    private typealias Form = VideoStudioMetrics.SettingsForm

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(VideoStudioCopy.videoSettings)
                        .font(EditorTheme.font(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(height: 24)
                    Text(verbatim: model.outputSummary(includesLength: false))
                        .font(EditorTheme.font(size: 13, design: .monospaced))
                        .foregroundStyle(theme.tools.secondaryText)
                        .frame(height: 18)
                }
                .lineLimit(1)
                .padding(.top, 2)
                Spacer(minLength: 0)
                Button {
                    onDone?()
                } label: {
                    Text(VideoStudioCopy.done)
                        .font(EditorTheme.font(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: Form.doneSize.width, height: Form.doneSize.height)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, -4)
            }
            .padding(.top, 12)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Form.rowGap) {
                    if model.missingLUTLookCount > 0 {
                        VideoMissingLUTBanner(count: model.missingLUTLookCount, onShowLook: showMissingLUTLook)
                    }
                    formRow(VideoStudioCopy.ratioTitle, height: VideoStudioMetrics.popUpHeight) {
                        VideoPopUpButton(
                            title: VideoStudioCopy.ratioTitle,
                            options: VideoAspect.allCases,
                            selected: model.recipe.aspect,
                            name: \.displayName,
                            set: { model.setAspect($0) },
                            showsTitle: false,
                            glyph: { AnyView(Self.ratioGlyph($0, side: 16)) }
                        )
                        .frame(width: Form.ratioWidth)
                    }
                    formRow(VideoStudioCopy.framingTitle) {
                        VideoDeskSegmented(
                            items: [
                                (VideoFraming.fit, VideoStudioCopy.fitOnBackground, "settings.fit"),
                                (VideoFraming.fill, VideoStudioCopy.fillCrop, "settings.fill"),
                            ],
                            selection: Binding(get: { model.recipe.framing }, set: { model.setFraming($0) }),
                            label: Text(VideoStudioCopy.framingTitle)
                        )
                    }
                    if model.recipe.framing == .fit {
                        formRow(VideoStudioCopy.backgroundTitle) {
                            VideoDeskSegmented(
                                items: VideoBackground.Kind.allCases.map { ($0, VideoStudioCopy.backgroundKind($0), "settings.background.\($0.rawValue)") },
                                selection: Binding(get: { model.recipe.background.kind }, set: { model.setBackgroundKind($0) }),
                                label: Text(VideoStudioCopy.backgroundTitle)
                            )
                        }
                        switch model.recipe.background.kind {
                        case .blur:
                            formRow(VideoStudioCopy.blur, height: VideoStudioMetrics.popUpHeight) { blurRow }
                        case .colour:
                            formRow("", height: VideoStudioMetrics.popUpHeight) { colourRow }
                        case .image:
                            formRow("", height: VideoStudioMetrics.popUpHeight) { imageRow }
                        }
                    }
                    let verdict = model.fourKVerdict
                    VStack(alignment: .leading, spacing: 2) {
                        formRow(VideoStudioCopy.resolutionTitle) {
                            VideoDeskSegmented(
                                items: VideoResolution.allCases.map { ($0, $0.displayName, "settings.resolution.\($0.rawValue)") },
                                selection: Binding(get: { model.recipe.resolution }, set: { model.setResolution($0) }),
                                label: Text(VideoStudioCopy.resolutionTitle),
                                // 4K without 4K clips: dim, refused, and
                                // said so (FS-12.10 §7).
                                disabled: verdict == .allowed ? [:] : [.uhd4K: VideoStudioCopy.unavailable(VideoResolution.uhd4K.displayName)]
                            )
                        }
                        if let reason = VideoStudioCopy.fourKReason(verdict) { formNote(reason) }
                    }
                    formRow(VideoStudioCopy.frameRateTitle) {
                        VideoDeskSegmented(
                            items: VideoFrameRate.allCases.map { ($0, "\($0.rawValue)", "settings.fps.\($0.rawValue)") },
                            selection: Binding(get: { model.recipe.frameRate }, set: { model.setFrameRate($0) }),
                            label: Text(VideoStudioCopy.frameRateTitle)
                        )
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        formRow(VideoStudioCopy.codecTitle) {
                            VideoDeskSegmented(
                                items: VideoCodec.allCases.map { ($0, $0.displayName, "settings.codec.\($0.rawValue)") },
                                selection: Binding(get: { model.recipe.codec }, set: { model.setCodec($0) }),
                                label: Text(VideoStudioCopy.codecTitle)
                            )
                        }
                        formNote(VideoStudioCopy.hevcNote)
                    }
                    formRow(VideoStudioCopy.output, height: VideoStudioMetrics.popUpHeight) {
                        Text(verbatim: model.outputSummary(includesLength: true))
                            .font(EditorTheme.font(size: 15, design: .monospaced))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    formNote(VideoStudioCopy.changesApplyRightAway)
                }
                .padding(.top, AppTheme.Spacing.sm)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, Form.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.tools.sheet)
        .task(id: model.recipe.background.imageAssetID) { checkBackgroundImage() }
    }

    /// A form row: the label 17 in 96 on the left, the control in 264.
    private func formRow<Control: View>(
        _ label: String,
        height: CGFloat = VideoStudioMetrics.Pool.segmentedHeight,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: Form.labelGap) {
            Text(label)
                .font(EditorTheme.font(size: 17))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: Form.labelWidth, alignment: .leading)
            control()
                .frame(width: Form.controlWidth, alignment: .leading)
        }
        .frame(height: height)
    }

    private func formNote(_ text: String) -> some View {
        Text(text)
            .font(EditorTheme.font(size: 13))
            .foregroundStyle(theme.tools.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            header
            Hairline(.panelDivider)
            ScrollView(showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    // Board ES_*: the look-LUT line at the panel's head
                    // (FS-12.06c §6).
                    if model.missingLUTLookCount > 0 {
                        VideoMissingLUTBanner(count: model.missingLUTLookCount, onShowLook: showMissingLUTLook)
                            .padding(.horizontal, 16)
                            .padding(.top, AppTheme.Spacing.xs)
                    }
                    ratioSection
                    framingRow
                    if model.recipe.framing == .fit { backgroundSection }
                    resolutionSection
                    frameRateSection
                    codecSection
                    outputRow
                }
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.tools.panelSolid)
        .task(id: model.recipe.background.imageAssetID) { checkBackgroundImage() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(VideoStudioCopy.videoSettings)
                    .font(EditorTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(verbatim: model.outputSummary(includesLength: showsLength))
                    .font(EditorTheme.font(size: 10.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                if let onDone { onDone() } else { model.showToolPanel(nil) }
            } label: {
                Image(systemName: "checkmark")
                    .font(EditorTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white))
                    // A 30 disc, a 44 target: grow the hit frame, then give
                    // the 7 back to the layout so the disc does not move.
                    .padding(7)
                    .contentShape(Rectangle())
                    .padding(-7)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(VideoStudioCopy.done))
        }
        .padding(.leading, inset)
        // ✓ 10 from the edge where the inset is 16 — phone and Duo inner
        // (board P6: x 362 of 402, DI5 the same); 8 on the Duo cover.
        .padding(.trailing, inset - 6)
        // Board P6/ES_P: the title 7 under the panel's top, the rule 6
        // under the second line; the Duo's column starts at the window's
        // top, so 17 there and the rule right under (board DI5: title 17,
        // RATIO 65).
        .padding(.top, window == .duoColumn ? 17 : 7)
        .padding(.bottom, window == .duoColumn ? 0 : 6)
    }

    // MARK: Sections

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .toolCaps()
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .bottomLeading)
            .padding(.horizontal, inset)
            .padding(.bottom, AppTheme.Spacing.xs)
    }

    private var ratioSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel(VideoStudioCopy.ratioHeader)
                // 15 under the rule, where the others are 9 under a row.
                .padding(.top, AppTheme.Spacing.xs)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(VideoAspect.allCases) { aspect in
                    choice(isOn: model.recipe.aspect == aspect, height: 30, fontSize: 13) {
                        model.setAspect(aspect)
                    } label: {
                        HStack(spacing: 6) {
                            Self.ratioGlyph(aspect, side: 12)
                            Text(verbatim: aspect.displayName)
                        }
                    }
                    .accessibilityLabel(Text(VideoStudioCopy.ratioLabel(aspect.displayName)))
                }
            }
            .padding(.horizontal, inset)
        }
    }

    private var framingRow: some View {
        HStack(spacing: 8) {
            choice(isOn: model.recipe.framing == .fit, height: 28, fontSize: 12.5) {
                model.setFraming(.fit)
            } label: { Text(VideoStudioCopy.fitOnBackground) }
            choice(isOn: model.recipe.framing == .fill, height: 28, fontSize: 12.5) {
                model.setFraming(.fill)
            } label: { Text(VideoStudioCopy.fillCrop) }
        }
        .padding(.horizontal, inset)
        .padding(.top, 8)
    }

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel(VideoStudioCopy.backgroundHeader)
            HStack(spacing: 8) {
                ForEach(VideoBackground.Kind.allCases) { kind in
                    choice(isOn: model.recipe.background.kind == kind, height: 28, fontSize: 12.5) {
                        model.setBackgroundKind(kind)
                    } label: { Text(VideoStudioCopy.backgroundKind(kind)) }
                }
            }
            .padding(.horizontal, inset)
            Group {
                switch model.recipe.background.kind {
                case .blur: blurRow
                case .colour: colourRow
                case .image: imageRow
                }
            }
            .padding(.horizontal, inset)
            .padding(.top, 8)
        }
    }

    private var blurRow: some View {
        HStack(spacing: 10) {
            Text(VideoStudioCopy.blur)
                .font(EditorTheme.font(size: 12.5))
                .foregroundStyle(.white.opacity(0.8))
            Slider(
                value: Binding(
                    get: { model.recipe.background.blurAmount },
                    set: { model.setBlurAmount($0) }
                ),
                in: VideoBackground.blurRange,
                onEditingChanged: { editing in
                    if editing { model.beginUndoGroup() } else { model.endUndoGroup() }
                }
            )
            .tint(.white)
            Text(verbatim: "\(Int(model.recipe.background.blurAmount.rounded()))")
                .font(EditorTheme.font(size: 12, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 30, alignment: .trailing)
        }
        .frame(height: 30)
    }

    /// Black · #808080 · white · a colour of one's own (FS-12.10 §4).
    private static let swatches: [OverlayColor] = [.black, OverlayColor(white: 128.0 / 255), .white]

    private var colourRow: some View {
        HStack(spacing: 12) {
            ForEach(Array(Self.swatches.enumerated()), id: \.offset) { _, swatch in
                let isOn = model.recipe.background.colour == swatch
                Button { model.setBackground(swatch) } label: {
                    Circle()
                        .fill(Color(red: swatch.red, green: swatch.green, blue: swatch.blue))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                        .selectionRing(isOn, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(VideoStudioCopy.colourSwatch(swatch)))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            ColorPicker(selection: Binding(
                get: {
                    let colour = model.recipe.background.colour
                    return Color(red: colour.red, green: colour.green, blue: colour.blue)
                },
                set: { picked in
                    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                    UIColor(picked).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                    model.pickBackgroundColour(OverlayColor(red: Double(red), green: Double(green), blue: Double(blue)))
                }
            ), supportsOpacity: false) { EmptyView() }
            .labelsHidden()
            .frame(width: 28, height: 28)
            .accessibilityLabel(Text(VideoStudioCopy.customColour))
            Spacer(minLength: 0)
        }
        .frame(height: isForm ? 30 : 28)
        // The panel's 4 under the swatches (board P6); the iPad form's row
        // centres it in 44 on its own.
        .padding(.bottom, isForm ? 0 : 4)
    }

    private var imageRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VideoBackgroundThumbnail(assetID: model.recipe.background.imageAssetID, photoLibrary: model.photoLibrary)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                Button { model.beginBackgroundImagePick() } label: {
                    Text(VideoStudioCopy.chooseImage)
                        .font(EditorTheme.font(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(VideoMediaPanelMetrics.tabFill(isOn: false))
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            if isBackgroundImageMissing {
                note(VideoStudioCopy.imageUnavailable)
            }
        }
    }

    private var resolutionSection: some View {
        let verdict = model.fourKVerdict
        return VStack(alignment: .leading, spacing: 0) {
            sectionLabel(VideoStudioCopy.resolutionHeader)
            HStack(spacing: 8) {
                ForEach(VideoResolution.allCases) { resolution in
                    let isLocked = resolution == .uhd4K && verdict != .allowed
                    choice(isOn: model.recipe.resolution == resolution, height: 30, fontSize: 13) {
                        model.setResolution(resolution)
                    } label: {
                        HStack(spacing: 4) {
                            if isLocked { Image(systemName: "lock.fill").font(EditorTheme.font(size: 10, weight: .semibold)) }
                            Text(verbatim: resolution.displayName)
                        }
                    }
                    .opacity(isLocked ? 0.35 : 1)
                    .disabled(isLocked)
                    .accessibilityLabel(Text(isLocked ? VideoStudioCopy.unavailable(resolution.displayName) : resolution.displayName))
                    .accessibilityHint(Text(isLocked ? (VideoStudioCopy.fourKReason(verdict) ?? "") : ""))
                }
            }
            .padding(.horizontal, inset)
            if let reason = VideoStudioCopy.fourKReason(verdict) {
                note(reason).padding(.horizontal, inset)
            }
        }
    }

    private var frameRateSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel(VideoStudioCopy.frameRateHeader)
            HStack(spacing: 8) {
                ForEach(VideoFrameRate.allCases) { rate in
                    choice(isOn: model.recipe.frameRate == rate, height: 28, fontSize: 12.5) {
                        model.setFrameRate(rate)
                    } label: { Text(verbatim: "\(rate.rawValue)") }
                    .accessibilityLabel(Text(VideoStudioCopy.framesPerSecond(rate.rawValue)))
                }
            }
            .padding(.horizontal, inset)
        }
    }

    private var codecSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel(VideoStudioCopy.codecHeader)
            HStack(spacing: 8) {
                ForEach(VideoCodec.allCases) { codec in
                    choice(isOn: model.recipe.codec == codec, height: 28, fontSize: 12.5) {
                        model.setCodec(codec)
                    } label: { Text(verbatim: codec.displayName) }
                }
            }
            .padding(.horizontal, inset)
            note(VideoStudioCopy.hevcNote).padding(.horizontal, inset)
        }
    }

    private var outputRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "film")
                    .font(EditorTheme.font(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text(VideoStudioCopy.output)
                    .font(EditorTheme.font(size: 12.5))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Text(verbatim: model.outputSummary(includesLength: showsLength))
                    .font(EditorTheme.font(size: 11.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(height: 38)
            note(VideoStudioCopy.changesApplyRightAway)
        }
        .padding(.horizontal, inset)
        .padding(.top, AppTheme.Spacing.xs)
    }

    // MARK: Pieces

    /// A choice in a row: white 20 % when on, 6 % when off, radius 8.
    private func choice(
        isOn: Bool,
        height: CGFloat,
        fontSize: CGFloat,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> some View
    ) -> some View {
        Button(action: action) {
            label()
                .font(EditorTheme.font(size: fontSize, weight: isOn ? .semibold : .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(VideoMediaPanelMetrics.tabFill(isOn: isOn))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(EditorTheme.font(size: 11.5))
            .foregroundStyle(.white.opacity(0.35))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 5)
            .padding(.bottom, 2)
    }

    /// A frame in a ratio — the glyph of the ratio buttons and of the
    /// Video Settings button.
    static func ratioGlyph(_ aspect: VideoAspect, side: CGFloat) -> some View {
        let ratio = aspect.ratio
        return RoundedRectangle(cornerRadius: 2, style: .continuous)
            .strokeBorder(Color.white, lineWidth: 1.4)
            .frame(width: ratio >= 1 ? side : side * ratio, height: ratio >= 1 ? side / ratio : side)
            .frame(width: side, height: side)
    }

    private func checkBackgroundImage() {
        guard let id = model.recipe.background.imageAssetID else {
            isBackgroundImageMissing = false
            return
        }
        isBackgroundImageMissing = model.serverFileURL(for: id) == nil
            && PhotoLibraryService.fetchAssets(ids: [id]).isEmpty
    }
}

/// The Image background's photo, small.
private struct VideoBackgroundThumbnail: View {
    let assetID: String?
    let photoLibrary: PhotoLibraryService
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .task(id: assetID) {
                image = nil
                guard let assetID, let asset = PhotoLibraryService.fetchAssets(ids: [assetID]).first else { return }
                _ = photoLibrary.requestThumbnail(
                    for: asset,
                    targetSize: CGSize(width: 28 * displayScale, height: 28 * displayScale),
                    resizeMode: .fast,
                    allowNetwork: false
                ) { result, _ in
                    if let result { image = result }
                }
            }
    }
}
