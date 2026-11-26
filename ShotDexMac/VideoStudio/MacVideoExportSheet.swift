import AppKit
import ShotDexKit
import SwiftUI

/// Export Video and Video Settings (FS-18.04 §5j, board `MAC_VideoExport`).
///
/// One sheet over the studio: Preset (the five places plus Custom), the
/// project's Video Settings when Custom is chosen, Save To, and the line of
/// what will be written. Settings changed here are the project's only when
/// Export (or Done) is clicked — one undo step for all of them; Cancel
/// leaves the project as it was. While the file is written the sheet shows
/// its progress and Cancel; at the end, where it went.
struct MacVideoExportSheet: View {
    enum Mode: String, Identifiable {
        /// Export Video: Preset, settings, Save To, Export.
        case export
        /// Video Settings alone (the toolbar pill, the inspector): Done.
        case settings
        var id: String { rawValue }
    }

    enum SaveTo: String, CaseIterable, Identifiable {
        case photos, movies
        var id: String { rawValue }
    }

    @Bindable var model: VideoStudioModel
    let mode: Mode
    let projectTitle: String
    @Environment(\.dismiss) private var dismiss
    @Environment(MacDependencies.self) private var dependencies
    @State private var unlockRequest: UnlockRequest?
    @State private var gateTask: Task<Void, Never>?

    // The settings as they stand in the sheet, written on Export / Done.
    @State private var target: VideoExportTarget = .custom
    @State private var aspect: VideoAspect = .r16x9
    @State private var framing: VideoFraming = .fill
    @State private var background: VideoBackground.Kind = .blur
    @State private var backgroundColor: OverlayColor = OverlayColor(white: 0)
    @State private var resolution: VideoResolution = .p1080
    @State private var frameRate: VideoFrameRate = .fps30
    @State private var codec: VideoCodec = .h264
    @State private var exportFraming: VideoFraming = .fill
    @State private var saveTo: SaveTo = .photos
    /// The last Save To, kept for the next export (a per-Mac preference).
    @AppStorage("videoStudio.export.saveTo") private var lastSaveTo = SaveTo.photos.rawValue
    @State private var hasLoaded = false

    private typealias M = MacVideoExportMetrics

    /// The demo library never writes to the user's Photos.
    private var photosAllowed: Bool {
        #if DEBUG
        !MacDemoLibrary.isOn
        #else
        true
        #endif
    }

    var body: some View {
        content
            .macUnlockSheet(item: $unlockRequest, access: dependencies.access)
            .onDisappear { gateTask?.cancel() }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.exportState {
            case .exporting(let progress): working(progress: progress)
            case .saving: working(progress: nil)
            case .idle, .failed:
                if mode == .export, let file = finishedFile { finished(file: file) } else { form }
            }
        }
        .frame(width: M.width)
        .background(MacTheme.Editor.panelSolid)
        .onAppear(perform: load)
        .onChange(of: model.exportState) { old, new in
            if new == .idle || { if case .failed = new { return true } else { return false } }() { isStopping = false }
            // Done while ShotDex is behind another app: the Dock says so.
            if new == .idle, old != .idle, !NSApp.isActive, finishedFile != nil {
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
        .accessibilityIdentifier("videoStudio.export")
    }

    // MARK: Form

    private var form: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(mode == .export ? String(localized: "Export Video", comment: "Mac Video Studio export sheet title")
                                     : String(localized: "Video Settings", comment: "Mac Video Studio settings sheet title"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MacTheme.Editor.label)
                Text(verbatim: summaryLine)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, M.sideInset)
            .padding(.top, 20)
            .padding(.bottom, 14)
            Rectangle().fill(MacTheme.Editor.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: M.rowGap) {
                    if mode == .export { presetRow }
                    if mode == .settings || target == .custom {
                        settings
                    } else if case .preset(let preset) = target, preset.aspect != aspect {
                        // The preset's frame is not the project's: how the project sits in it.
                        row(String(localized: "Framing", comment: "Mac Video Studio export"),
                            note: String(localized: "Your project is \(aspect.displayName); this preset is \(preset.aspect.displayName). Framing is for this export only.", comment: "Mac Video Studio export: a preset of another ratio")) {
                            framingSegments($exportFraming).frame(width: M.wideControl)
                        }
                    }
                    if mode == .export { saveToRow }
                    if wasStopped, finishedFile == nil, model.exportState == .idle {
                        Text("Export stopped. Nothing was saved.", comment: "Mac Video Studio export: after Stop Export")
                            .font(.system(size: 12))
                            .foregroundStyle(MacTheme.Editor.secondaryText)
                            .padding(.leading, M.labelWidth + M.labelGap)
                    }
                    if case .failed(let message) = model.exportState {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: message)
                                .font(.system(size: 12))
                                .foregroundStyle(MacTheme.redText)
                                .fixedSize(horizontal: false, vertical: true)
                            if model.exportFailureOffersSettings, photosAllowed {
                                Button(String(localized: "Open Privacy Settings", comment: "Mac Video Studio export: Photos refused the video")) {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            }
                        }
                        .padding(.leading, M.labelWidth + M.labelGap)
                    }
                }
                .padding(.horizontal, M.sideInset)
                .padding(.vertical, 16)
            }
            .frame(maxHeight: M.bodyMaxHeight)
            .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(MacTheme.Editor.hairline).frame(height: 1)
            HStack(spacing: 10) {
                Text(verbatim: outputLine)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 8)
                MacVideoSheetButton(title: String(localized: "Cancel", comment: "Mac Video Studio export"), isDefault: false) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                MacVideoSheetButton(title: mode == .export ? String(localized: "Export", comment: "Mac Video Studio export: starts writing the file")
                                                           : String(localized: "Done", comment: "Mac Video Studio settings: keeps the settings"),
                                    isDefault: true) {
                    apply()
                    guard mode == .export else { dismiss(); return }
                    // Needs ShotDex Unlock after the free week; the project stays a draft (FS-27 §3.2).
                    gateTask = Task {
                        await dependencies.access.runPaid(.videoStudioExport, present: { unlockRequest = $0 }) {
                            // The sheet went while the purchase was read: nothing starts.
                            guard !Task.isCancelled else { return }
                            start()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, M.sideInset)
            .frame(height: M.footerHeight)
        }
    }

    private var presetRow: some View {
        row(String(localized: "Preset", comment: "Mac Video Studio export: where the video is going"),
            note: model.fourKVerdict != .allowed
                ? String(localized: "Presets set the size for this export only. YouTube 4K is off: \(model.fourKPresetRefusal ?? "")", comment: "Mac Video Studio export: presets, with why 4K is off")
                : String(localized: "Reels / TikTok, YouTube, YouTube 4K, Instagram 4:5 and Square set the size for this export only.", comment: "Mac Video Studio export: presets do not change the project")) {
            MacVideoPopUp(title: targetTitle(target),
                          label: String(localized: "Preset: \(targetName(target))", comment: "Mac Video Studio export: the preset pop-up"),
                          leadingSymbol: "slider.horizontal.3") {
                ForEach(VideoExportPreset.allCases) { preset in
                    let refused = preset.resolution == .uhd4K && model.fourKVerdict != .allowed
                    Button { target = .preset(preset) } label: {
                        MacVideoPopUpItem("\(preset.name) — \(preset.specLine)", isOn: target == .preset(preset))
                    }
                    .disabled(refused)
                }
                Divider()
                Button { target = .custom } label: { MacVideoPopUpItem(targetTitle(.custom), isOn: target == .custom) }
            }
            .frame(width: M.wideControl)
        }
    }

    private var saveToRow: some View {
        row(String(localized: "Save To", comment: "Mac Video Studio export: where the file goes"),
            note: saveTo == .photos
                ? String(localized: "The video is also listed in Video Projects.", comment: "Mac Video Studio export: Save To Photos")
                : photosAllowed
                    ? String(localized: "A file in your Movies folder; the project stays in Video Projects.", comment: "Mac Video Studio export: Save To Movies")
                    : String(localized: "The demo library writes a file, never to your Photos library.", comment: "Mac Video Studio export: Save To in the demo")) {
            MacVideoPopUp(title: saveToName(saveTo),
                          label: String(localized: "Save To: \(saveToName(saveTo))", comment: "Mac Video Studio export: the Save To pop-up")) {
                ForEach(SaveTo.allCases) { place in
                    Button { saveTo = place } label: { MacVideoPopUpItem(saveToName(place), isOn: saveTo == place) }
                        .disabled(place == .photos && !photosAllowed)
                }
            }
            .frame(width: M.wideControl)
        }
        .padding(.top, 4)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: M.rowGap) {
            if mode == .export {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Video Settings", comment: "Mac Video Studio export: section over the project's settings")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                        .frame(height: 22, alignment: .bottom)
                    Text("Saved to the project when you click Export. Cancel leaves the project unchanged.", comment: "Mac Video Studio export: when the settings are kept")
                        .font(.system(size: 11))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                }
                .padding(.top, 4)
            }
            row(String(localized: "Ratio", comment: "Mac Video Studio settings: the frame's shape")) {
                MacVideoPopUp(title: aspect.displayName, label: String(localized: "Ratio: \(aspect.displayName)", comment: "Mac Video Studio settings: the ratio pop-up"),
                              leadingSymbol: "rectangle") {
                    ForEach(VideoAspect.allCases) { option in
                        Button { aspect = option } label: { MacVideoPopUpItem(option.displayName, isOn: option == aspect) }
                    }
                }
                .frame(width: M.popUpWidth)
            }
            row(String(localized: "Framing", comment: "Mac Video Studio settings")) { framingSegments($framing).frame(width: M.wideControl) }
            if framing == .fit {
                row(String(localized: "Background", comment: "Mac Video Studio settings: what shows around a fitted clip")) {
                    HStack(spacing: 10) {
                        MacVideoSegments(options: [VideoBackground.Kind.blur, .colour].map(Choice.init),
                                         selection: Binding(get: { Choice(background) }, set: { background = $0.value }),
                                         title: \.title)
                            .frame(width: M.narrowControl)
                        if background == .colour {
                            ColorPicker("", selection: Binding(
                                get: { Color(cgColor: TextOverlayLayout.cgColor(backgroundColor)) },
                                set: { color in
                                    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                                    backgroundColor = OverlayColor(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent))
                                }), supportsOpacity: false)
                                .labelsHidden()
                                .frame(width: 44, height: 24)
                                .accessibilityLabel(String(localized: "Background Color", comment: "Mac Video Studio settings"))
                        }
                    }
                }
            }
            row(String(localized: "Resolution", comment: "Mac Video Studio settings"), note: model.fourKPresetRefusal) {
                MacVideoSegments(options: VideoResolution.allCases.map(Choice.init),
                                 selection: Binding(get: { Choice(resolution) }, set: { choice in
                                     if choice.value == .uhd4K, model.fourKVerdict != .allowed { return }
                                     resolution = choice.value
                                 }),
                                 title: \.title,
                                 isDisabled: { $0.value == .uhd4K && model.fourKVerdict != .allowed })
                    .frame(width: M.wideControl)
            }
            row(String(localized: "Frame Rate", comment: "Mac Video Studio settings")) {
                MacVideoSegments(options: VideoFrameRate.allCases.map(Choice.init),
                                 selection: Binding(get: { Choice(frameRate) }, set: { frameRate = $0.value }), title: \.title)
                    .frame(width: M.narrowControl)
            }
            row(String(localized: "Codec", comment: "Mac Video Studio settings"),
                note: codec == .hevc ? String(localized: "HEVC is about 40% smaller; some older devices can’t play it.", comment: "Mac Video Studio settings: HEVC's trade") : nil) {
                MacVideoSegments(options: VideoCodec.allCases.map(Choice.init),
                                 selection: Binding(get: { Choice(codec) }, set: { codec = $0.value }), title: \.title)
                    .frame(width: M.narrowControl)
            }
        }
    }

    private func framingSegments(_ selection: Binding<VideoFraming>) -> some View {
        MacVideoSegments(options: VideoFraming.allCases.map(Choice.init),
                         selection: Binding(get: { Choice(selection.wrappedValue) }, set: { selection.wrappedValue = $0.value }),
                         title: \.title)
    }

    /// Board: a 100pt label, right-aligned, 12 from its control; a note
    /// sits 6 under the control and the label stays at the row's top.
    private func row(_ label: String, note: String? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: M.labelGap) {
            Text(verbatim: label)
                .font(.system(size: 13))
                .foregroundStyle(MacTheme.Editor.secondaryText)
                .frame(width: M.labelWidth, alignment: .trailing)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 6) {
                content()
                if let note {
                    Text(verbatim: note)
                        .font(.system(size: 11))
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: M.rowHeight)
    }

    // MARK: Working and finished

    private func working(progress: Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(progress == nil ? String(localized: "Saving to Photos…", comment: "Mac Video Studio export: the file is going into Photos")
                                 : String(localized: "Exporting \(projectTitle)…", comment: "Mac Video Studio export: writing the file"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MacTheme.Editor.label)
            if let progress {
                ProgressView(value: progress)
                    .tint(MacTheme.Editor.accent)
                    .accessibilityLabel(String(localized: "Export progress", comment: "Mac Video Studio export"))
                    .accessibilityValue("\(Int((progress * 100).rounded()))%")
                Text(verbatim: "\(Int((progress * 100).rounded()))% · \(outputLine)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.secondaryText)
            } else {
                ProgressView().controlSize(.small)
            }
            HStack {
                Spacer()
                Button(isStopping ? String(localized: "Stopping…", comment: "Mac Video Studio export: the stop is on its way")
                                  : String(localized: "Stop Export", comment: "Mac Video Studio export: stops writing the file")) {
                    isStopping = true
                    wasStopped = true
                    model.cancelExport()
                }
                // Not on Esc: a stray key must not throw away minutes of encoding.
                .disabled(progress == nil || isStopping)
            }
        }
        .padding(20)
    }

    /// The file a Save To folder export left, or the Photos save, once done.
    private var finishedFile: URL? {
        guard model.exportState == .idle, hasStarted else { return nil }
        if let file = model.composedFile { return file }
        // Photos: only a save made by this export, not one left from before.
        return model.savedAssetID != nil && model.savedAssetID != savedBefore ? URL(string: "photos:") : nil
    }

    @State private var hasStarted = false
    @State private var savedBefore: String?
    @State private var isStopping = false
    /// The export Stop ended: the form says so instead of bouncing back silently.
    @State private var wasStopped = false
    @State private var originalBackground: VideoBackground.Kind = .blur

    private func finished(file: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Exported", comment: "Mac Video Studio export: done")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MacTheme.Editor.label)
            Text(file.isFileURL
                 ? String(localized: "Saved as \(file.lastPathComponent) in \((file.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath).", comment: "Mac Video Studio export: where the file went")
                 : String(localized: "Saved to your Photos library. It is also listed in Video Projects.", comment: "Mac Video Studio export: saved to Photos"))
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.Editor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if file.isFileURL {
                    Button(String(localized: "Show in Finder", comment: "Mac Video Studio export")) {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
                }
                Button(String(localized: "Done", comment: "Mac Video Studio export: closes the sheet")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    // MARK: Values

    private func load() {
        guard !hasLoaded else { return }
        hasLoaded = true
        let recipe = model.recipe
        target = model.exportTarget
        aspect = recipe.aspect
        framing = recipe.framing
        originalBackground = recipe.background.kind
        background = recipe.background.kind == .image ? .blur : recipe.background.kind
        backgroundColor = recipe.background.colour
        resolution = recipe.resolution
        frameRate = recipe.frameRate
        codec = recipe.codec
        exportFraming = model.exportFraming
        saveTo = photosAllowed ? (SaveTo(rawValue: lastSaveTo) ?? .photos) : .movies
        isStopping = false
        if case .failed = model.exportState { model.exportState = .idle }
    }

    /// Everything the sheet changed, as one undo step — none when nothing
    /// changed. A preset leaves the project's settings alone; an Image
    /// background is kept unless Blur or Color was picked here.
    private func apply() {
        if mode == .settings || target == .custom {
            let recipe = model.recipe
            let backgroundChanged = framing == .fit
                && (background != (originalBackground == .image ? .blur : originalBackground)
                    || (background == .colour && recipe.background.colour != backgroundColor))
            let changed = recipe.aspect != aspect || recipe.framing != framing || backgroundChanged
                || recipe.resolution != resolution || recipe.frameRate != frameRate || recipe.codec != codec
            if changed {
                model.beginUndoGroup()
                model.setAspect(aspect)
                model.setFraming(framing)
                if backgroundChanged {
                    if background == .colour { model.setBackground(backgroundColor) } else { model.setBackgroundKind(.blur) }
                }
                model.setResolution(resolution)
                model.setFrameRate(frameRate)
                model.setCodec(codec)
                model.endUndoGroup()
            }
        }
        if mode == .export {
            model.chooseExportTarget(target)
            model.setExportFraming(exportFraming)
        }
    }

    private func start() {
        if photosAllowed { lastSaveTo = saveTo.rawValue }
        wasStopped = false
        model.composedFile = nil
        savedBefore = model.savedAssetID
        isStopping = false
        model.exportFileTitle = projectTitle
        model.exportFileDestination = saveTo == .photos ? nil : Self.moviesFolder
        hasStarted = true
        model.export()
    }

    /// ~/Movies/ShotDex, or a folder of its own in the temporary directory for the demo.
    static var moviesFolder: URL {
        #if DEBUG
        if MacDemoLibrary.isOn {
            return FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexDemo Exports", isDirectory: true)
        }
        #endif
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        return movies.appendingPathComponent("ShotDex", isDirectory: true)
    }

    // MARK: Words

    private var summaryLine: String {
        let clips = MacInflect.string("^[\(model.recipe.clips.count) clip](inflect: true)", comment: "Mac Video Studio: how many clips")
        return [clips, model.recipe.aspect.displayName, VideoStudioMetrics.compactTimecode(model.totalDuration)].joined(separator: " · ")
    }

    /// "1920×1080 · 0:24.0 · H.264 · ~30 MB": what this sheet would write now.
    private var outputLine: String {
        var recipe = model.recipe
        recipe.aspect = aspect
        recipe.framing = framing
        recipe.resolution = resolution
        recipe.frameRate = frameRate
        recipe.codec = codec
        let spec = VideoExportSpec.make(target: mode == .export ? target : .custom, framing: exportFraming, recipe: recipe)
        let size = spec.size
        let estimate = VideoExportEstimate.label(spec.estimatedBytes(duration: model.totalDuration))
        return "\(Int(size.width))×\(Int(size.height)) · \(VideoStudioMetrics.compactTimecode(model.totalDuration)) · \(spec.codec.displayName) · \(estimate)"
    }

    private func targetName(_ target: VideoExportTarget) -> String {
        switch target {
        case .preset(let preset): preset.name
        case .custom: String(localized: "Custom", comment: "Mac Video Studio export: the project's own settings")
        }
    }

    /// "Custom — 16:9 · 1080p · 30 fps", "YouTube — 1920×1080 · 30 fps".
    private func targetTitle(_ target: VideoExportTarget) -> String {
        switch target {
        case .preset(let preset): "\(preset.name) — \(preset.specLine)"
        case .custom: "\(targetName(.custom)) — \(aspect.displayName) · \(resolution.displayName) · \(frameRate.rawValue) fps"
        }
    }

    private func saveToName(_ place: SaveTo) -> String {
        switch place {
        case .photos: String(localized: "Photos Library", comment: "Mac Video Studio export: Save To")
        case .movies: String(localized: "Movies Folder", comment: "Mac Video Studio export: Save To a file in ~/Movies/ShotDex")
        }
    }
}

/// Board `MAC_VideoExport`: a 640-wide sheet.
enum MacVideoExportMetrics {
    static let width: CGFloat = 640
    static let sideInset: CGFloat = 24
    static let labelWidth: CGFloat = 100
    static let labelGap: CGFloat = 12
    static let rowHeight: CGFloat = 28
    static let rowGap: CGFloat = 12
    static let popUpWidth: CGFloat = 140
    static let wideControl: CGFloat = 300
    static let narrowControl: CGFloat = 210
    static let footerHeight: CGFloat = 68
    static let bodyMaxHeight: CGFloat = 470
    static let button = CGSize(width: 88, height: 28)
}

/// Cancel and Export (board: 88×28, r8; Export on the accent, Cancel on `fill`).
struct MacVideoSheetButton: View {
    let title: String
    let isDefault: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 13, weight: isDefault ? .semibold : .regular))
                .foregroundStyle(isDefault ? MacTheme.Editor.background : MacTheme.Editor.label)
                .frame(minWidth: MacVideoExportMetrics.button.width, minHeight: MacVideoExportMetrics.button.height)
                .padding(.horizontal, 4)
                .background(isDefault ? MacTheme.Editor.accent : MacTheme.Editor.fill,
                            in: RoundedRectangle(cornerRadius: MacTheme.Editor.buttonRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A segmented option for one of the settings' enums.
private struct Choice<Value: Hashable>: Hashable, Identifiable {
    let value: Value
    init(_ value: Value) { self.value = value }
    var id: Value { value }
    var title: String {
        switch value {
        case let resolution as VideoResolution: resolution.displayName
        case let rate as VideoFrameRate: "\(rate.rawValue)"
        case let codec as VideoCodec: codec.displayName
        case let framing as VideoFraming:
            framing == .fit ? String(localized: "Fit on Background", comment: "Mac Video Studio settings: framing")
                            : String(localized: "Fill (Crop)", comment: "Mac Video Studio settings: framing")
        case let kind as VideoBackground.Kind:
            kind == .blur ? String(localized: "Blur", comment: "Mac Video Studio settings: background")
                          : kind == .colour ? String(localized: "Color", comment: "Mac Video Studio settings: background")
                                            : String(localized: "Image", comment: "Mac Video Studio settings: background")
        default: "\(value)"
        }
    }
}

extension Notification.Name {
    /// Opens Export Video (object "export") or Video Settings ("settings").
    static let macVideoOpenExport = Notification.Name("macVideoOpenExport")
}
