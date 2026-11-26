import Photos
import SwiftUI
import UIKit

/// Full-screen automatic playback of a run of photos, as Photos' Slideshow
/// does: each photo holds for a beat, then cross-fades into the next.
///
/// Deliberately plain. Photos' own slideshow carries themes and music; those
/// belong to Video Studio here, which already composes a real movie from a
/// selection. This is the lightweight "just show them to me" version, so it
/// stays a viewer, not an export.
///
/// While a display shows ShotDex (FS-26 §5, row 28h) the slideshow runs on
/// the external screen and the device turns into the presenter view — the
/// photo on the big screen, the next one, the counter, the timer and the
/// controls (boards `IP_ExternalDisplay`, `PH_ExternalDisplay`,
/// `DI_ExternalDisplay` state `slideshow`; geometry `SlideshowPresenterLayout`).
/// Unplugged, it pauses where it is and goes on full screen (FS-26 §6, AC-9).
/// The rules live in Domain (`SlideshowRun`, `SlideshowStage`,
/// `SlideshowCommand`).
struct SlideshowScreen: View {
    /// Where to start — normally the photo the viewer was showing.
    let startIndex: Int
    /// The album the run comes from, for the presenter's title.
    var title: String?
    /// The index row of a photo (file name, camera line), if there is one.
    var metadata: (String) -> PhotoMetadata? = { _ in nil }
    /// Started from Hidden: never on the external screen (FS-26 §4, AC-15).
    var isPrivate = false

    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(ExternalDisplayModel.self) private var externalDisplay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    @State private var run: SlideshowRun
    /// The photo on the device, at the size its stage draws it, and which
    /// photo it is (kept up until the next one is decoded).
    @State private var image: UIImage?
    @State private var imageId: String?
    /// The presenter's Next, thumbnail-sized, and which photo it is: drawn
    /// only while it is still the run's next.
    @State private var nextImage: UIImage?
    @State private var nextImageId: String?
    /// The pixel size it was decoded at: a new slot size (rotation) asks again.
    @State private var nextImagePixels: CGSize = .zero
    @State private var areControlsVisible = true
    @State private var advanceTask: Task<Void, Never>?
    @State private var controlsHideTask: Task<Void, Never>?
    @State private var layout = SlideshowPresenterLayout.make(size: .zero)
    @AppStorage(SettingsKeys.slideshowSeconds) private var secondsPerPhoto = 3.0
    @AppStorage(SettingsKeys.externalDisplayShowsInfo) private var showsInfo = false

    /// The range the interval stepper walks, in seconds per photo.
    private static let intervals: [Double] = [2, 3, 5, 8, 12]

    init(assetIds: [String], startIndex: Int, title: String? = nil,
         metadata: @escaping (String) -> PhotoMetadata? = { _ in nil }, isPrivate: Bool = false) {
        self.startIndex = startIndex
        self.title = title
        self.metadata = metadata
        self.isPrivate = isPrivate
        _run = State(initialValue: SlideshowRun(assetIds: assetIds, startIndex: startIndex))
    }

    private var stage: SlideshowStage {
        .resolve(isProjecting: externalDisplay.isProjecting, isPrivate: isPrivate)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch stage {
            case .fullScreen: fullScreen.transition(.opacity)
            // Window coordinates: the boards place everything from the
            // screen's corner, the bar under the island by the safe area.
            case .presenter: presenter.ignoresSafeArea().transition(.opacity)
            }
            keyButtons
        }
        // Unplugged or plugged in: the two stages cross-fade instead of
        // swapping in one frame.
        .animation(reduceMotion ? nil : AppTheme.Motion.standard, value: stage)
        // VoiceOver's two-finger scrub ends it on both stages.
        .accessibilityAction(.escape) { perform(.end) }
        .background {
            // The window: the safe area's size plus its insets (a reader that
            // ignores the safe area reports no insets, and one that keeps it
            // a smaller size).
            GeometryReader { proxy in
                let insets = proxy.safeAreaInsets
                let window = CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                                    height: proxy.size.height + insets.top + insets.bottom)
                let measured = SlideshowPresenterLayout.make(size: window, safeTop: insets.top,
                                                             safeBottom: insets.bottom)
                Color.clear.onChange(of: measured, initial: true) { _, new in layout = new }
            }
        }
        .statusBarHidden()
        .preferredColorScheme(.dark)
        // The device's pictures for the stage, then the next beat. Re-armed
        // after every load rather than run on a timer, so a slow photo never
        // causes two advances to pile up.
        .task(id: loadKey) { await loadImages(loadKey) }
        .onChange(of: run.current, initial: true) { _, _ in project() }
        .onChange(of: stage) { old, new in
            run.stageChanged(from: old, to: new)
            if run.isPaused { advanceTask?.cancel() }
            if new == .fullScreen {
                areControlsVisible = true
                scheduleControlsHide()
            }
        }
        .onChange(of: secondsPerPhoto) { _, _ in
            if !run.isPaused { scheduleAdvance() }
        }
        .onAppear { scheduleControlsHide() }
        .onDisappear {
            advanceTask?.cancel()
            controlsHideTask?.cancel()
            externalDisplay.endSlideshow()
        }
        // FS-26 §6: under the full-screen slideshow's Close, 12pt clear of it.
        .externalDisplayDisconnectToast(top: Self.fullScreenTopInset + 52 + 12, dark: true)
        #if DEBUG
        // `-ShotDexFakeExternalDisplay pip`: this cover hides the app-level corner.
        .overlay(alignment: stage == .presenter && layout.style == .stacked ? .topTrailing : .bottomTrailing) {
            if ExternalScreenPreview.showsPictureInPicture {
                ExternalScreenPictureInPicture()
                    .padding(.top, stage == .presenter && layout.style == .stacked ? layout.barTop + 44 : 0)
                    .ignoresSafeArea()
            }
        }
        #endif
    }

    // MARK: Full screen (FS-02.04 §7)

    private var fullScreen: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .ignoresSafeArea()
                    .id(imageId)
                    .transition(.opacity)
            } else {
                ProgressView().tint(.white)
            }

            if areControlsVisible {
                fullScreenControls
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { toggleControls() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Show Controls", comment: "Slideshow, VoiceOver: bring back the hidden controls")) {
            areControlsVisible = true
            scheduleControlsHide()
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: imageId)
        .animation(.easeOut(duration: 0.2), value: areControlsVisible)
    }

    private var fullScreenControls: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .glassBackground(Circle())
                .accessibilityLabel("Close slideshow")

                Spacer()

                Menu {
                    intervalPicker
                } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 52, height: 52)
                }
                .foregroundStyle(.white)
                .glassBackground(Circle())
                .accessibilityLabel("Seconds per photo")
                .accessibilityValue(Text("\(Int(secondsPerPhoto))s per photo"))
            }
            .padding(.horizontal, 20)
            // Clear of the screen's rounded corners once the status bar is
            // hidden (iPad, the Duo: the bar sat on the top edge).
            .padding(.top, Self.fullScreenTopInset)

            Spacer()

            HStack(spacing: 12) {
                fullScreenButton("backward.end", "Previous Photo") { perform(.previous) }
                fullScreenButton(run.isPaused ? "play.fill" : "pause.fill",
                                 run.isPaused ? "Resume" : "Pause") { perform(.togglePause) }
                fullScreenButton("forward.end", "Next Photo") { perform(.next) }
            }
            .padding(.bottom, 24)

            counterText
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
                .padding(.bottom, 16)
        }
    }

    private func fullScreenButton(
        _ systemImage: String,
        _ label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .medium))
                .frame(width: 56, height: 56)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .glassBackground(Circle())
        .accessibilityLabel(label)
    }

    private var intervalPicker: some View {
        Picker("Seconds per photo", selection: $secondsPerPhoto) {
            ForEach(Self.intervals, id: \.self) { value in
                Text("\(Int(value))s per photo").tag(value)
            }
        }
    }

    private var counterText: Text {
        Text("\(run.position) of \(run.count)").monospacedDigit()
    }

    // MARK: Presenter view (FS-26 §5)

    private var presenter: some View {
        let isWide = layout.style == .sideBySide
        return ZStack(alignment: .topLeading) {
            topBar
                .frame(width: max(0, layout.size.width - Self.barInset * 2), height: 44)
                .offset(x: Self.barInset, y: layout.barTop)

            sectionLabel(Text("Now Showing", comment: "Slideshow presenter: over the photo the external screen shows"))
                .offset(x: layout.now.minX, y: layout.nowLabelTop)
            photo(image, id: imageId, radius: AppTheme.Radius.lg, in: layout.now,
                  label: filename(run.current).isEmpty
                    ? Text("Current photo", comment: "Slideshow presenter, VoiceOver: the photo on the external screen (no file name known)")
                    : Text("Current photo, \(filename(run.current))",
                           comment: "Slideshow presenter, VoiceOver: the photo on the external screen and its file name"))
            caption
                .frame(width: layout.now.width)
                .offset(x: layout.now.minX, y: layout.captionTop)

            sectionLabel(Text("Next", comment: "Slideshow presenter: over the photo that comes after this one"))
                .offset(x: layout.next.minX, y: layout.nextLabelTop)
            photo(nextImageId == run.next ? nextImage : nil, id: run.next, radius: AppTheme.Radius.md, in: layout.next,
                  label: filename(run.next).isEmpty
                    ? Text("Next photo", comment: "Slideshow presenter, VoiceOver: the photo that comes next (no file name known)")
                    : Text("Next photo, \(filename(run.next))",
                           comment: "Slideshow presenter, VoiceOver: the photo that comes next and its file name"))

            if isWide {
                VStack(alignment: .leading, spacing: layout.columnSpacing) {
                    counterText.font(.system(size: 28, weight: .semibold))
                    intervalSection
                    showInfoRow
                    blankButton(showsKey: true)
                }
                .frame(width: layout.controls.width, alignment: .leading)
                .offset(x: layout.controls.minX, y: layout.controls.minY)
            } else {
                counterText.font(.system(size: 28, weight: .semibold))
                    .offset(x: layout.counter.x, y: layout.counter.y)
                if let nextCaptionTop = layout.nextCaptionTop {
                    Text(verbatim: filename(run.next))
                        .accessibilityHidden(true) // read with the Next photo
                        .font(.footnote)
                        .foregroundStyle(EditorTheme.secondaryText)
                        .lineLimit(2)
                        .frame(width: max(0, layout.size.width - layout.counter.x - layout.margin), alignment: .leading)
                        .offset(x: layout.counter.x, y: nextCaptionTop)
                }
                VStack(alignment: .leading, spacing: layout.columnSpacing) {
                    intervalSection
                    showInfoRow
                }
                .frame(width: layout.controls.width)
                .offset(x: layout.controls.minX, y: layout.controls.minY)
                if let blankTop = layout.blankTop {
                    blankButton(showsKey: false)
                        .frame(width: layout.controls.width)
                        .offset(x: layout.controls.minX, y: blankTop)
                }
            }

            transport
                .position(layout.transportCenter)

            if let hintTop = layout.hintTop {
                Text("← → change photo · Space pauses · B blanks the display · Esc ends",
                     comment: "Slideshow presenter: the keyboard keys, under the play controls")
                    .font(.footnote)
                    .foregroundStyle(EditorTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: hintWidth)
                    .offset(x: hintLeading, y: hintTop)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .animation(reduceMotion ? nil : .easeInOut(duration: AppTheme.Motion.externalCrossfadeDuration), value: imageId)
        // Controls over a photo the room is looking at: no larger than the
        // first accessibility size, so the fixed frames hold.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// The key line: centred on the screen on iPad, under Now on the Duo.
    private var hintWidth: CGFloat {
        layout.isTall ? layout.size.width - layout.margin * 2 : layout.now.width
    }

    private var hintLeading: CGFloat {
        layout.isTall ? layout.margin : layout.now.minX
    }

    private var topBar: some View {
        // Full words where the bar is wide (iPad); `End` on a phone and the
        // Duo, as the boards draw it. VoiceOver reads End Slideshow on all.
        let endTitle = layout.isTall
            ? Text("End Slideshow", comment: "Slideshow presenter: ends the slideshow (also Esc)")
            : Text("End", comment: "Slideshow presenter on a phone: ends the slideshow")
        return ZStack {
            VStack(spacing: 0) {
                Text(verbatim: titleText)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    Image(systemName: "display").font(.caption).accessibilityHidden(true)
                    Text(statusText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .font(.footnote)
                .foregroundStyle(EditorTheme.secondaryText)
            }
            .padding(.horizontal, endReserve)
            .accessibilityElement(children: .combine)

            HStack {
                Button { perform(.end) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                        endTitle
                    }
                    .font(.body)
                    .padding(.horizontal, layout.isTall ? 18 : 16)
                    .frame(height: 44)
                    .background(Capsule().fill(Self.controlFill))
                    .overlay(Capsule().stroke(EditorTheme.trackBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityLabel(Text("End Slideshow", comment: "Slideshow presenter: ends the slideshow (also Esc)"))
                Spacer(minLength: 0)
            }
        }
    }

    /// What the room's screen is doing: black, stopped, or playing.
    private var statusText: String {
        if externalDisplay.isBlank {
            return String(localized: "External Display Blank", comment: "Viewer status pill: the external screen is black (Blank Display)")
        }
        if run.isPaused {
            return String(localized: "Paused on External Display", comment: "Slideshow presenter: the slideshow on the external screen is paused")
        }
        return String(localized: "Playing on External Display", comment: "Viewer status pill: the video plays on the external screen; the phone shows its still")
    }

    /// Room kept clear of the End button on both sides, so the title stays
    /// centred on the screen.
    private var endReserve: CGFloat {
        layout.isTall ? 178 : 90
    }

    private var titleText: String {
        if let title, !title.isEmpty {
            return String(localized: "Slideshow · \(title)", comment: "Slideshow presenter title: the album the slideshow plays, e.g. Slideshow · Kyoto")
        }
        return String(localized: "Slideshow")
    }

    private func sectionLabel(_ text: Text) -> some View {
        text
            .accessibilityAddTraits(.isHeader)
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.2)
            .foregroundStyle(EditorTheme.secondaryText)
    }

    /// A photo fitted into `frame` (the presenter's slots are 3:2; another
    /// shape sits in the middle with black around it), crossfading by id.
    private func photo(_ image: UIImage?, id: String?, radius: CGFloat, in frame: CGRect, label: Text) -> some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .id(id)
                    .transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(EditorTheme.panelSolid)
            }
        }
        .frame(width: frame.width, height: frame.height)
        // One element per slot, labelled where it is made.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
        .offset(x: frame.minX, y: frame.minY)
    }

    /// File name left, the camera line right (the line Show Info puts on
    /// the external screen).
    private var caption: some View {
        let row = run.current.flatMap(metadata)
        let name = filename(run.current)
        let line = row.flatMap {
            ExternalInfoLine.text(camera: $0.normalizedCameraModel ?? $0.cameraModel,
                                  lens: $0.normalizedLensModel ?? $0.lensModel,
                                  shutter: $0.shutterSpeedDisplay, aperture: $0.aperture, iso: $0.iso,
                                  filename: nil)
        }
        return HStack(spacing: 12) {
            Text(verbatim: name).lineLimit(1)
            Spacer(minLength: 0)
            if let line { Text(verbatim: line).lineLimit(1).monospacedDigit() }
        }
        .font(layout.isTall ? .subheadline : .footnote)
        .foregroundStyle(EditorTheme.secondaryText)
    }

    private func filename(_ id: String?) -> String {
        guard let id else { return "" }
        return metadata(id)?.originalFilename ?? ""
    }

    private var intervalSection: some View {
        // 6 under a 20pt line: the board's 8 under its 18pt one.
        VStack(alignment: .leading, spacing: 6) {
            Text("Seconds per photo")
                .accessibilityHidden(true) // the picker's own label
                .font(.subheadline)
                .foregroundStyle(EditorTheme.secondaryText)
            Picker("Seconds per photo", selection: $secondsPerPhoto) {
                ForEach(Self.intervals, id: \.self) { value in
                    Text(verbatim: "\(Int(value))")
                        .accessibilityLabel(Text("\(Int(value))s per photo"))
                        .tag(value)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel(Text("Seconds per photo"))
        }
    }

    private var showInfoRow: some View {
        Toggle(isOn: $showsInfo) {
            Text(ExternalDisplayMenuItem.showInfo.title)
        }
        .frame(minHeight: SlideshowPresenterLayout.rowHeight)
    }

    private func blankButton(showsKey: Bool) -> some View {
        let isBlank = externalDisplay.isBlank
        return Button { perform(.toggleBlank) } label: {
            HStack(spacing: 8) {
                Image(systemName: "display").accessibilityHidden(true)
                Text(ExternalDisplayMenuItem.blankDisplay.title)
                if showsKey {
                    Text(verbatim: "B")
                        .font(.subheadline)
                        .foregroundStyle(EditorTheme.secondaryText)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: SlideshowPresenterLayout.rowHeight)
            .background(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                .fill(isBlank ? EditorTheme.chipSelected : Self.controlFill))
            .overlay(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)
                .stroke(EditorTheme.trackBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(isBlank ? [.isSelected, .isToggle] : .isToggle)
        .accessibilityValue(ExternalDisplayStatusPill.statusText(isBlank: isBlank))
    }

    private var transport: some View {
        HStack(spacing: 32) {
            transportButton("backward.end.fill", size: 52, label: "Previous Photo") { perform(.previous) }
            Button { perform(.togglePause) } label: {
                Image(systemName: run.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: SlideshowPresenterLayout.transportHeight,
                           height: SlideshowPresenterLayout.transportHeight)
                    .background(Circle().fill(.white))
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel(run.isPaused ? "Resume" : "Pause")
            transportButton("forward.end.fill", size: 52, label: "Next Photo") { perform(.next) }
        }
    }

    private func transportButton(_ systemImage: String, size: CGFloat, label: LocalizedStringKey,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .medium))
                .frame(width: size, height: size)
                .background(Circle().fill(Self.controlFill))
                .overlay(Circle().stroke(EditorTheme.trackBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
    }

    /// The full-screen stage's top row below the safe area.
    private static let fullScreenTopInset: CGFloat = 12

    /// The top bar's inset from the screen's sides (all three boards).
    private static let barInset: CGFloat = 16

    /// The presenter's control fill (board: white 10 %), the tier-D chip.
    private static let controlFill = EditorTheme.trackChip

    // MARK: Keys (FS-26 §5)

    /// ← → Space B Esc, one key command per `SlideshowCommand.Key`, on both
    /// stages (`B` only while there is an external screen). A first
    /// responder with priority over the system: hidden SwiftUI shortcut
    /// buttons inside this cover lost → and Esc to the focus system.
    private var keyButtons: some View {
        keyResponder
    }

    private var keyResponder: some View {
        SlideshowKeyResponder(
            commands: SlideshowCommand.Key.allCases.compactMap { key in
                SlideshowCommand.command(for: key, stage: stage).map {
                    SlideshowKeyResponder.Binding(input: Self.input(key), title: keyTitle($0), command: $0)
                }
            },
            perform: perform
        )
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private static func input(_ key: SlideshowCommand.Key) -> String {
        switch key {
        case .leftArrow: UIKeyCommand.inputLeftArrow
        case .rightArrow: UIKeyCommand.inputRightArrow
        case .space: " "
        case .b: "b"
        case .escape: UIKeyCommand.inputEscape
        }
    }

    /// The name the ⌘-hold list shows for a key.
    private func keyTitle(_ command: SlideshowCommand) -> String {
        switch command {
        case .previous: String(localized: "Previous Photo")
        case .next: String(localized: "Next Photo")
        case .togglePause: run.isPaused ? String(localized: "Resume") : String(localized: "Pause")
        case .toggleBlank: ExternalDisplayMenuItem.blankDisplay.title
        case .end: String(localized: "End Slideshow", comment: "Slideshow presenter: ends the slideshow (also Esc)")
        }
    }

    // MARK: Playback

    private func perform(_ command: SlideshowCommand) {
        switch run.perform(command) {
        case .toggleBlank?:
            externalDisplay.toggleBlank()
        case .end?:
            dismiss()
        default:
            switch command {
            case .togglePause:
                if run.isPaused { advanceTask?.cancel() } else { scheduleAdvance() }
            case .previous, .next:
                // The load of the new photo arms the next beat.
                advanceTask?.cancel()
            case .toggleBlank, .end:
                break
            }
            scheduleControlsHide()
        }
    }

    /// The photo the run is on goes to the external screen, with the next
    /// one to decode ahead; outside Hidden only. Reported while no display is
    /// connected too, so plugging one in shows the slideshow's photo.
    private func project() {
        guard !isPrivate, let current = run.current else { return }
        externalDisplay.showSlideshow(current, next: run.next)
    }

    /// Waits out the hold, then advances; the load of the new photo arms the
    /// next one.
    private func scheduleAdvance() {
        advanceTask?.cancel()
        advanceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(secondsPerPhoto))
            guard !Task.isCancelled, !run.isPaused, run.count > 1 else { return }
            run.step(by: 1)
        }
    }

    private struct LoadKey: Equatable {
        var current: String?
        var next: String?
        var stage: SlideshowStage
        var nowPixels: CGSize
        var nextPixels: CGSize
    }

    /// The device decodes no more than it draws: the screen's size on its
    /// own, or the presenter's two slots (the display-sized decode is the
    /// external screen's, FS-26 §7).
    private var loadKey: LoadKey {
        LoadKey(current: run.current, next: stage == .presenter ? run.next : nil, stage: stage,
                       nowPixels: stage == .presenter ? pixels(layout.now.size) : ActiveDisplay.pixelSize(),
                       nextPixels: stage == .presenter ? pixels(layout.next.size) : .zero)
    }

    private func pixels(_ size: CGSize) -> CGSize {
        CGSize(width: (size.width * displayScale).rounded(), height: (size.height * displayScale).rounded())
    }

    /// The photo on screen, then the next beat — armed once Now is up, so
    /// the hold is the seconds chosen, not seconds plus the Next decode —
    /// and the Next thumbnail alongside.
    private func loadImages(_ key: LoadKey) async {
        if key.next == nil { nextImage = nil; nextImageId = nil }
        guard let current = key.current, key.nowPixels.width > 0 else { return }
        let nextTarget = key.next.flatMap {
            key.nextPixels.width > 0 && ($0 != nextImageId || key.nextPixels != nextImagePixels) ? $0 : nil
        }
        async let nextLoad: UIImage? = nextTarget == nil ? nil : loadFinal(nextTarget!, targetSize: key.nextPixels)
        let loaded = await loadFinal(current, targetSize: key.nowPixels)
        guard !Task.isCancelled else { _ = await nextLoad; return }
        if let loaded {
            image = loaded
            imageId = current
        } else if imageId != current {
            // Never the previous photo under this one's name and counter.
            image = nil
            imageId = nil
        }
        if !run.isPaused { scheduleAdvance() }
        if let next = nextTarget, let thumb = await nextLoad, !Task.isCancelled {
            nextImage = thumb
            nextImageId = next
            nextImagePixels = key.nextPixels
        }
    }

    /// PhotoKit's final rendition of one photo, or `nil` when it has none.
    /// A load the run moved past (its task cancelled) stops its request, so
    /// pressing Next fast does not pile decodes up.
    private func loadFinal(_ id: String, targetSize: CGSize) async -> UIImage? {
        guard let asset = PhotoLibraryService.fetchAssets(ids: [id]).first else { return nil }
        let request = SlideshowImageRequest(manager: photoLibrary.imageManager)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                request.continuation = continuation
                request.id = photoLibrary.requestDetailImage(
                    for: asset,
                    targetSize: targetSize,
                    allowNetwork: true,
                    progress: { _ in }
                ) { result, isDegraded in
                    // The Bool is PhotoKit's degraded flag, not "is final".
                    // Wait for the real rendition: a slideshow holds each
                    // photo long enough that the wait costs nothing, and a
                    // blurry flash before the sharp frame would be obvious.
                    // No image at all ends the wait either way.
                    guard result == nil || !isDegraded else { return }
                    request.finish(result)
                }
                if Task.isCancelled { request.cancel() }
            }
        } onCancel: {
            Task { @MainActor in request.cancel() }
        }
    }

    private func toggleControls() {
        areControlsVisible.toggle()
        if areControlsVisible { scheduleControlsHide() }
    }

    /// Full screen only: the presenter's controls stay up.
    private func scheduleControlsHide() {
        controlsHideTask?.cancel()
        guard stage == .fullScreen else { return }
        controlsHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            // Never hidden under VoiceOver or Switch Control: there is no
            // tap to bring them back.
            guard !Task.isCancelled, stage == .fullScreen, !run.isPaused,
                  !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning else { return }
            areControlsVisible = false
        }
    }
}

/// The slideshow's keys as UIKit key commands on a view that keeps first
/// responder while the slideshow is up (the pattern of `CompareKeyResponder`).
private struct SlideshowKeyResponder: UIViewRepresentable {
    struct Binding {
        let input: String
        let title: String
        let command: SlideshowCommand
    }

    let commands: [Binding]
    let perform: (SlideshowCommand) -> Void

    func makeUIView(context: Context) -> KeyView {
        let view = KeyView()
        view.bindings = commands
        view.perform = perform
        return view
    }

    func updateUIView(_ view: KeyView, context: Context) {
        view.bindings = commands
        view.perform = perform
    }

    final class KeyView: UIView {
        var bindings: [Binding] = []
        var perform: ((SlideshowCommand) -> Void)?

        override var canBecomeFirstResponder: Bool { true }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            Task { @MainActor [weak self] in
                guard let self, self.window != nil, !self.isFirstResponder else { return }
                self.becomeFirstResponder()
            }
        }

        override var keyCommands: [UIKeyCommand]? {
            bindings.map { binding in
                let command = UIKeyCommand(title: binding.title, action: #selector(run(_:)),
                                           input: binding.input, modifierFlags: [])
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        @objc private func run(_ sender: UIKeyCommand) {
            guard let binding = bindings.first(where: { $0.input == sender.input }) else { return }
            perform?(binding.command)
        }
    }
}

/// One PhotoKit request of the slideshow: resumed once, with the image or
/// with `nil` when cancelled.
@MainActor
private final class SlideshowImageRequest {
    /// The manager the request went to (the library's caching one): a
    /// cancel sent elsewhere is a no-op.
    let manager: PHImageManager
    var id = PHInvalidImageRequestID

    init(manager: PHImageManager) {
        self.manager = manager
    }
    var continuation: CheckedContinuation<UIImage?, Never>?

    func finish(_ image: UIImage?) {
        continuation?.resume(returning: image)
        continuation = nil
    }

    func cancel() {
        if id != PHInvalidImageRequestID { manager.cancelImageRequest(id) }
        finish(nil)
    }
}
