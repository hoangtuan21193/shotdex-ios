import Photos
import MediaPlayer
import SwiftUI
import UniformTypeIdentifiers

/// FS-12.19 §3 — Quick Video: the album plays as a video at once, full
/// screen, with no controls. One tap shows them (Back · Edit in Studio ·
/// AirPlay · Music · Length · Aspect · Export); they go after 3 s or on the
/// next tap, as in the photo viewer. Boards `PH_QV_*`, `IP_QV_*`, `DI_QV_*`,
/// `DC_QV_*`.
struct QuickVideoScreen: View {
    let launch: QuickVideoLaunch

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppDependencies.self) private var dependencies

    @State private var model: QuickVideoModel?
    @StateObject private var importedMusic = ImportedMusicStore()
    @State private var showsChrome = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var hideChrome: Task<Void, Never>?
    @State private var isMusicImporterPresented = false
    @State private var isMusicLibraryPresented = false
    /// Read again whenever the app comes back: Settings may have changed it.
    @State private var isMusicAccessDenied = MusicLibraryImport.isDenied
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var unlockRequest: UnlockRequest?
    @State private var studioCreation: Creation?
    @State private var savedMessage: String?

    /// DEBUG `-ShotDexQuickVideoKeepsChrome`: the controls never hide. A UI
    /// route waits for the app to go idle before each tap, and a playing
    /// video never does, so the 3 s timer always wins the race.
    private static let keepsChrome: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ShotDexQuickVideoKeepsChrome")
        #else
        false
        #endif
    }()

    /// Board geometry (`PH_QV_*`, `IP_QV_*`, `DI_QV_*`).
    private enum Metrics {
        /// The bottom group on a wide screen, centred.
        static let wideGroupWidth: CGFloat = 700
        /// Export at the right of that group.
        static let wideExportWidth: CGFloat = 140
        /// The title card's baseline above the bottom edge.
        static let titleLift: CGFloat = 180
        static let topScrim: CGFloat = 180
        static let bottomScrim: CGFloat = 280
        static let replayButton: CGFloat = 72
    }

    /// DEBUG `-ShotDexCreateVideoOpensStudio`: Create Video and Make Video
    /// open the bare Studio, as before FS-12.19, so the UI routes written
    /// against the Studio still land there. `Tools/ui-drive` passes it
    /// unless a script opts out with `-ShotDexCreateVideoOpensQuickVideo`.
    private static let opensStudioDirectly: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ShotDexCreateVideoOpensStudio")
        #else
        false
        #endif
    }()

    var body: some View {
        if Self.opensStudioDirectly {
            DirectStudioHost(launch: launch)
        } else {
            quickVideo
        }
    }

    private var quickVideo: some View {
        ZStack {
            theme.tools.background.ignoresSafeArea()
            if let studio = model?.studio, let player = studio.player {
                PlayerLayerView(player: player)
                    .ignoresSafeArea()
                titleCard(studio)
                creditCard(studio)
            }
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { toggleChrome() }
                // VoiceOver's way to the controls (§8): the whole picture is
                // one button.
                .accessibilityElement()
                .accessibilityLabel(showsChrome ? "Hide Controls" : "Show Controls")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { toggleChrome() }
            if let model {
                if model.hasFailed { failure }
                if model.isBuilding { building }
                if let studio = model.studio, hasEnded(studio) { replay(studio) }
                if showsChrome { chrome(model) }
                if let studio = model.studio { exportProgress(studio) }
            }
            #if DEBUG
            // `-ShotDexFakeExternalDisplay pip`: the app-level corner is under
            // this cover, so the screen draws the external screen too.
            if ExternalScreenPreview.showsPictureInPicture {
                ExternalScreenPictureInPicture()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 80)
                    .ignoresSafeArea()
            }
            #endif
        }
        .toolsColorScheme()
        // The end shows the controls with the replay button (§3).
        .onChange(of: model?.studio.map(hasEnded) ?? false) { _, ended in
            guard ended else { return }
            hideChrome?.cancel()
            withAnimation(EditorTheme.animation) { showsChrome = true }
        }
        .statusBarHidden(!showsChrome)
        .persistentSystemOverlays(showsChrome ? .automatic : .hidden)
        .task {
            guard model == nil else { return }
            let created = QuickVideoModel(launch: launch, dependencies: dependencies)
            model = created
            created.setExternalDisplay(dependencies.externalDisplay.isProjecting)
            await created.start()
        }
        .onDisappear { model?.close() }
        // A TV showing ShotDex: the playing project goes up on it, 16:9 and
        // filling it (FS-12.19 §5, FS-26 §4 Quick Video row); chrome stays here.
        .projectsStudioToExternalDisplay(model?.studio, images: [:])
        .onChange(of: dependencies.externalDisplay.isProjecting, initial: true) { _, projecting in
            model?.setExternalDisplay(projecting)
        }
        .onChange(of: model?.isExporting ?? false) { _, exporting in
            if !exporting { model?.exportEnded() }
        }
        .externalDisplayDisconnectToast(top: 64, dark: true)
        .fileImporter(isPresented: $isMusicImporterPresented, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result, let model else { return }
            Task { await model.importMusic(from: url, into: importedMusic) }
        }
        .sheet(isPresented: $isMusicLibraryPresented) {
            MusicLibraryPicker { item in
                isMusicLibraryPresented = false
                guard let item, let model else { return }
                Task { await pickFromMusic(item, model: model) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { isMusicAccessDenied = MusicLibraryImport.isDenied }
        }
        .unlockSheet(item: $unlockRequest)
        .alert(
            "Quick Video",
            isPresented: Binding(get: { model?.errorMessage != nil }, set: { if !$0 { model?.errorMessage = nil } }),
            presenting: model?.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .alert(
            "Couldn't Export",
            isPresented: Binding(get: { exportFailure != nil }, set: { if !$0 { model?.studio?.exportState = .idle } }),
            presenting: exportFailure
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .alert(
            "Saved to Photos",
            isPresented: Binding(get: { savedMessage != nil }, set: { if !$0 { savedMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        }
        .fullScreenCover(item: $studioCreation, onDismiss: { dismiss() }) { creation in
            VideoStudioScreen(assets: [], mode: .multiClip, onSaved: { _ in }, restoring: creation)
        }
    }

    private var exportFailure: String? {
        if case .failed(let message) = model?.studio?.exportState { return message }
        return nil
    }

    // MARK: - Playing

    /// The opening card. The exported file carries it as text overlays; the
    /// preview does not bake overlays, so it is drawn here over the player.
    @ViewBuilder
    private func titleCard(_ studio: VideoStudioModel) -> some View {
        if studio.currentTime < QuickVideoGenerator.titleSeconds, let model, !model.title.isEmpty || !model.dateLine.isEmpty {
            VStack(spacing: AppTheme.Spacing.sm) {
                Text(model.title)
                    .font(.largeTitle.weight(.bold))
                Text(model.dateLine)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(theme.tools.secondaryText)
            }
            .foregroundStyle(theme.tools.panelText)
            .multilineTextAlignment(.center)
            .shadow(color: theme.tools.rulerValueShadow, radius: 10, y: 2)
            .padding(.horizontal, AppTheme.Spacing.xl)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, Metrics.titleLift)
            .allowsHitTesting(false)
            .transition(.opacity)
            .animation(EditorTheme.animation, value: studio.currentTime < QuickVideoGenerator.titleSeconds)
        }
    }

    /// The closing credit of the bundled songs (§6), over the last 3 s like
    /// the exported file's overlay — drawn here for the same reason as the
    /// title card.
    @ViewBuilder
    private func creditCard(_ studio: VideoStudioModel) -> some View {
        // Not once it has ended: Play Again sits where the credit would.
        let isShowing = studio.totalDuration - studio.currentTime <= QuickVideoGenerator.creditSeconds && !hasEnded(studio)
        if isShowing, let model, !model.musicCredits.isEmpty {
            VStack(spacing: AppTheme.Spacing.md) {
                Text("Music")
                    .font(.footnote.weight(.semibold))
                ForEach(model.musicCredits, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.caption)
                }
            }
            .foregroundStyle(theme.tools.panelText)
            .multilineTextAlignment(.center)
            .shadow(color: theme.tools.rulerValueShadow, radius: 10, y: 2)
            .padding(.horizontal, AppTheme.Spacing.xl)
            .allowsHitTesting(false)
            .transition(.opacity)
            .animation(EditorTheme.animation, value: isShowing)
        }
    }

    /// Nothing could be loaded (§3).
    private var failure: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            Text("Couldn't load these photos. They may still be in iCloud.")
                .font(EditorTheme.font(.callout, weight: .semibold))
                .foregroundStyle(theme.tools.panelText)
                .multilineTextAlignment(.center)
            Button("Back") { close() }
                .buttonStyle(.primaryAction)
        }
        .padding(AppTheme.Spacing.xl)
        .editorGlass(cornerRadius: AppTheme.Radius.lg)
        .padding(.horizontal, AppTheme.Size.screenMargin)
    }

    private var building: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            ProgressView().progressTint(.tool)
            Text("Making your video…")
                .font(EditorTheme.font(.footnote, weight: .semibold))
                .foregroundStyle(theme.tools.secondaryText)
        }
        .padding(AppTheme.Spacing.xl)
        .editorGlass(cornerRadius: AppTheme.Radius.lg)
        .allowsHitTesting(false)
    }

    private func hasEnded(_ studio: VideoStudioModel) -> Bool {
        !studio.isPlaying && studio.totalDuration > 0 && studio.currentTime >= studio.totalDuration - 0.1
    }

    private func replay(_ studio: VideoStudioModel) -> some View {
        Button {
            studio.seek(to: 0)
            studio.togglePlayback()
        } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.title2.weight(.semibold))
                .foregroundStyle(theme.tools.panelText)
                .frame(width: Metrics.replayButton, height: Metrics.replayButton)
                .editorGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play Again")
    }

    // MARK: - Chrome

    private func chrome(_ model: QuickVideoModel) -> some View {
        VStack(spacing: 0) {
            HStack {
                roundButton(systemImage: "chevron.left", label: "Back") { close() }
                Spacer(minLength: AppTheme.Spacing.md)
                topPill(model)
            }
            Spacer(minLength: 0)
            if sizeClass == .regular {
                VStack(spacing: AppTheme.Spacing.sm) {
                    status(model)
                    HStack(spacing: AppTheme.Spacing.sm) {
                        choices(model)
                        Spacer(minLength: AppTheme.Spacing.md)
                        exportButton(model).frame(width: Metrics.wideExportWidth)
                    }
                }
                .frame(maxWidth: Metrics.wideGroupWidth)
            } else {
                VStack(spacing: AppTheme.Spacing.sm) {
                    status(model)
                    HStack(spacing: AppTheme.Spacing.sm) { choices(model) }
                    exportButton(model).padding(.top, AppTheme.Spacing.sm)
                }
            }
        }
        .padding(.horizontal, AppTheme.Size.screenMargin)
        .padding(.vertical, AppTheme.Spacing.sm)
        .background(alignment: .top) { scrim(top: true) }
        .background(alignment: .bottom) { scrim(top: false) }
        .transition(.opacity)
    }

    private func scrim(top: Bool) -> some View {
        LinearGradient(
            colors: [theme.tools.cropDim, .clear],
            startPoint: top ? .top : .bottom,
            endPoint: top ? .bottom : .top
        )
        .frame(height: top ? Metrics.topScrim : Metrics.bottomScrim)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func roundButton(systemImage: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.tools.panelText)
                .frame(width: AppTheme.Size.glassButton, height: AppTheme.Size.glassButton)
                .editorGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func topPill(_ model: QuickVideoModel) -> some View {
        HStack(spacing: AppTheme.Spacing.xs) {
            Button { openInStudio(model) } label: {
                Text("Edit in Studio")
                    .font(EditorTheme.font(.callout, weight: .semibold))
                    .foregroundStyle(theme.tools.panelText)
                    .padding(.leading, AppTheme.Spacing.lg)
                    .frame(minHeight: AppTheme.Size.glassButton)
            }
            .buttonStyle(.plain)
            .disabled(model.studio == nil || model.isExporting)
            VideoRoutePicker()
                .frame(width: AppTheme.Size.darkActionIcon, height: AppTheme.Size.darkActionIcon)
                .padding(.trailing, AppTheme.Spacing.xs)
        }
        .frame(height: AppTheme.Size.glassButton)
        .editorGlass(Capsule())
    }

    private func status(_ model: QuickVideoModel) -> some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            Text(model.usageLine)
                .font(EditorTheme.font(.footnote).monospacedDigit())
                .foregroundStyle(theme.tools.secondaryText)
                .lineLimit(1)
            if let studio = model.studio {
                ProgressView(value: min(studio.currentTime, studio.totalDuration), total: max(studio.totalDuration, 0.01))
                    .progressTint(.tool)
                    .accessibilityLabel("Playback position")
            }
        }
    }

    @ViewBuilder
    private func choices(_ model: QuickVideoModel) -> some View {
        Menu {
            Button { chooseMusic { await model.setMusic(.none) } } label: {
                Label("No Music", systemImage: model.music == .none ? "checkmark" : "")
            }
            Section("Included Songs") {
                ForEach(MusicTrackCatalog.availableTracks) { track in
                    Button { chooseMusic { await model.setMusic(.bundled(track)) } } label: {
                        // A menu row reads a second Text as its subtitle.
                        Label(track.displayName, systemImage: model.music == .bundled(track) ? "checkmark" : "")
                        Text(track.mood.title)
                    }
                }
            }
            if !importedMusic.tracks.isEmpty {
                Section("My Music") {
                    ForEach(importedMusic.tracks) { track in
                        Button { chooseMusic { await model.setMusic(.imported(track)) } } label: {
                            Label(track.displayName, systemImage: model.music == .imported(track) ? "checkmark" : "")
                        }
                    }
                }
            }
            Button("From Music…", systemImage: "music.note.list") {
                Task {
                    if await MusicLibraryImport.requestAccess() {
                        isMusicLibraryPresented = true
                    } else {
                        isMusicAccessDenied = true
                    }
                }
            }
            .disabled(isMusicAccessDenied)
            if isMusicAccessDenied {
                // Refused once: the system will not ask again (§6).
                Button("Allow Music Access in Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("From Files…", systemImage: "folder") { isMusicImporterPresented = true }
        } label: {
            pill(model.music.title, systemImage: "music.note", grows: true)
        }
        .accessibilityLabel("Music: \(model.music.title)")
        .disabled(model.isExporting)
        .simultaneousGesture(TapGesture().onEnded { holdChrome() })

        Menu {
            ForEach(QuickVideoLength.allCases) { length in
                Button { model.setLength(length); scheduleHide() } label: {
                    Label(length.title, systemImage: model.length == length ? "checkmark" : "")
                }
            }
        } label: {
            pill(model.length.title, systemImage: nil, grows: false)
        }
        .accessibilityLabel("Length: \(model.length.title)")
        .disabled(model.isExporting)
        .simultaneousGesture(TapGesture().onEnded { holdChrome() })

        Menu {
            ForEach([VideoAspect.r9x16, .r1x1, .r16x9], id: \.self) { aspect in
                Button { model.setAspect(aspect); scheduleHide() } label: {
                    Label(aspect.displayName, systemImage: model.effectiveAspect == aspect ? "checkmark" : "")
                }
            }
        } label: {
            pill(model.effectiveAspect.displayName, systemImage: nil, grows: false)
        }
        .accessibilityLabel("Aspect: \(model.effectiveAspect.displayName)")
        .disabled(model.isExporting)
        .simultaneousGesture(TapGesture().onEnded { holdChrome() })
    }

    /// On the phone Music takes the room the other two leave: a song's
    /// name is the one label that runs long.
    private func pill(_ text: String, systemImage: String?, grows: Bool) -> some View {
        HStack(spacing: AppTheme.Spacing.xs) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down")
                .font(EditorTheme.font(.caption, weight: .bold))
                .foregroundStyle(theme.tools.secondaryText)
        }
        .font(EditorTheme.font(.callout, weight: .semibold))
        .foregroundStyle(theme.tools.panelText)
        .padding(.horizontal, AppTheme.Spacing.md)
        .frame(maxWidth: sizeClass != .regular && grows ? .infinity : nil, minHeight: AppTheme.Size.minTouch)
        .fixedSize(horizontal: !grows, vertical: false)
        .editorGlass(Capsule())
        .contentShape(Capsule())
    }

    private func exportButton(_ model: QuickVideoModel) -> some View {
        Button("Export") { export(model) }
            .buttonStyle(.primaryAction)
            .disabled(model.studio == nil || model.isBuilding || model.isExporting)
    }

    // MARK: - Progress

    @ViewBuilder
    private func exportProgress(_ studio: VideoStudioModel) -> some View {
        switch studio.exportState {
        case .exporting(let fraction):
            progressCard(Text("Exporting \(fraction, format: .percent.precision(.fractionLength(0)))"))
        case .saving:
            progressCard(Text("Saving to Photos…"))
        case .idle, .failed:
            EmptyView()
        }
    }

    private func progressCard(_ text: Text) -> some View {
        VStack(spacing: AppTheme.Spacing.md) {
            ProgressView().progressTint(.tool)
            text
                .font(EditorTheme.font(.footnote, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.tools.panelText)
        }
        .padding(AppTheme.Spacing.xl)
        .editorGlass(cornerRadius: AppTheme.Radius.lg)
    }

    // MARK: - Actions

    private func toggleChrome() {
        withAnimation(EditorTheme.animation) { showsChrome.toggle() }
        scheduleHide()
    }

    /// A menu is open: hiding the controls now would close it under the
    /// finger. A menu closed without a pick still lets them go, later.
    private func holdChrome() {
        scheduleHide(after: .seconds(10))
    }

    private func scheduleHide(after delay: Duration = .seconds(3)) {
        hideChrome?.cancel()
        // VoiceOver reaches the controls one swipe at a time; they stay.
        // At the end they stay with the replay button.
        let ended = model?.studio.map(hasEnded) ?? false
        guard showsChrome, !voiceOverEnabled, !Self.keepsChrome, !ended else { return }
        hideChrome = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            withAnimation(EditorTheme.animation) { showsChrome = false }
        }
    }

    /// A song picked in the Music library: copied into My Music, or the §6
    /// message when Apple Music protects it or only streams it.
    private func pickFromMusic(_ item: MPMediaItem, model: QuickVideoModel) async {
        do {
            let track = try await MusicLibraryImport.copy(item, into: importedMusic)
            await model.setMusic(.imported(track))
        } catch MusicLibraryImport.Failure.protectedOrStreamed {
            model.errorMessage = String(localized: "This song is protected or streamed from Apple Music, so it can't be used in a video. Choose a song downloaded to this \(UIDevice.current.model), or add one from Files.")
        } catch {
            model.errorMessage = String(localized: "This song can't be read. Choose another one.")
        }
    }

    /// A song is read before the video rebuilds; the controls stay meanwhile.
    private func chooseMusic(_ work: @escaping @MainActor () async -> Void) {
        hideChrome?.cancel()
        Task {
            await work()
            scheduleHide()
        }
    }

    private func close() {
        model?.close()
        dismiss()
    }

    private func openInStudio(_ model: QuickVideoModel) {
        do {
            studioCreation = try model.saveDraftForStudio()
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    private func export(_ model: QuickVideoModel) {
        hideChrome?.cancel()
        Task {
            await dependencies.access.runPaid(.videoStudioExport, present: { unlockRequest = $0 }) {
                // Read after the gate: a choice made meanwhile has a new project.
                guard let studio = model.studio, !model.isChangePending else {
                    model.errorMessage = String(localized: "The video changed while you waited. Tap Export again.")
                    return
                }
                model.prepareExport()
                studio.onSaved = { assetID in
                    model.recordExport(assetID: assetID)
                    savedMessage = ""
                }
                studio.export()
                // Refused before it started (no room, no Photos access): the
                // TV gets its ratio back now, not after an export that never ran.
                if !model.isExporting { model.exportEnded() }
            }
        }
    }
}

extension QuickVideoLength {
    var title: String {
        switch self {
        case .short: String(localized: "Short")
        case .oneMinute: String(localized: "1 Minute")
        case .threeMinutes: String(localized: "3 Minutes")
        case .allPhotos: String(localized: "All Photos")
        }
    }
}

/// DEBUG `-ShotDexCreateVideoOpensStudio`: the bare Studio, its assets read
/// once (not on every body pass). The old Create Video route saved nothing
/// back either.
private struct DirectStudioHost: View {
    let launch: QuickVideoLaunch
    @State private var assets: [PHAsset]?

    var body: some View {
        if let assets {
            VideoStudioScreen(assets: assets, mode: .multiClip, onSaved: { _ in })
        } else {
            Color.clear.onAppear { assets = launch.loadAssets() }
        }
    }
}
