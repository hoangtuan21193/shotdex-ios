import AVFoundation
import Photos
import SwiftUI

/// What a Quick Video is made of: an album (or a selection) and what to call
/// it on the opening card.
struct QuickVideoLaunch: Identifiable {
    let id = UUID()
    /// Read off the main actor when the screen starts: an album of 55k
    /// photos is not turned into an array on the tap.
    let loadAssets: @Sendable () -> [PHAsset]
    let title: String

    init(title: String, loadAssets: @escaping @Sendable () -> [PHAsset]) {
        self.title = title
        self.loadAssets = loadAssets
    }

    /// Assets already in hand (a selection).
    init(assets: [PHAsset], title: String) {
        let assets = assets
        self.init(title: title) { assets }
    }
}

/// FS-12.19 — the Memories-style screen's state. It does not play anything
/// itself: each choice (music, length, aspect) makes a fresh project with
/// `QuickVideoGenerator`, and a `VideoStudioModel` with no draft store plays
/// and exports it — the same render path as the Studio, never a second one.
@MainActor @Observable
final class QuickVideoModel {
    enum Music: Equatable {
        case none
        case imported(ImportedMusicTrack)

        var title: String {
            switch self {
            case .none: String(localized: "No Music")
            case .imported(let track): track.displayName
            }
        }
    }

    let title: String
    private(set) var dateLine = ""
    private(set) var studio: VideoStudioModel?
    private(set) var plan: QuickVideoPlan?
    private(set) var isBuilding = true
    private(set) var length: QuickVideoLength = .short
    /// nil = from the pictures (D10).
    private(set) var aspect: VideoAspect?
    private(set) var music: Music = .none
    /// A message that does not end the screen (a song that cannot be read).
    var errorMessage: String?
    /// Nothing could be loaded: the screen says so and offers Back (§3).
    private(set) var hasFailed = false

    private let loadAssets: @Sendable () -> [PHAsset]
    private var items: [QuickVideoItem] = []
    /// The project still loading: it holds the shared Studio session too,
    /// so the next build has to close it before loading its own.
    private var loadingStudio: VideoStudioModel?
    /// The last music the user asked for, read or not yet.
    private var requestedMusic: Music = .none
    private let exportID = UUID().uuidString
    private let dependencies: AppDependencies
    private var song: QuickVideoSong?
    private var generation = 0
    private var musicToken = 0
    private var isClosed = false
    private var pendingBuild: Task<Void, Never>?
    private var loadTask: Task<([QuickVideoItem], String)?, Never>?

    init(launch: QuickVideoLaunch, dependencies: AppDependencies) {
        self.dependencies = dependencies
        title = launch.title
        loadAssets = launch.loadAssets
    }

    /// "Using 12 of 240 items · 0:31" — what actually loaded, so a picture
    /// still in iCloud counts as left out (§8).
    var usageLine: String {
        guard let plan, let studio else { return "" }
        let time = Duration.seconds(studio.totalDuration).formatted(.time(pattern: .minuteSecond))
        return String(localized: "Using \(studio.recipe.clips.count) of \(plan.totalCount) items · \(time)")
    }

    var isExporting: Bool {
        switch studio?.exportState {
        case .exporting, .saving: true
        default: false
        }
    }

    /// The ratio on the Aspect row and in the exported file: the user's, or
    /// the pictures' (D10) — never the TV's.
    var effectiveAspect: VideoAspect { aspect ?? plan?.recipe.aspect ?? .r9x16 }

    /// A TV shows ShotDex: the video plays 16:9 on both screens, filling the
    /// TV (FS-12.19 §5, chosen 2026-12-11). A ratio change is a composition
    /// edit in the Studio, so nothing rebuilds.
    private(set) var isOnExternalDisplay = false

    /// What the player shows right now.
    private var playingAspect: VideoAspect { isOnExternalDisplay ? .r16x9 : effectiveAspect }

    // MARK: - Choices

    func start() async {
        // Reading thousands of assets' properties is not for the main actor.
        // Back during a long read stops it between assets.
        let loadAssets = loadAssets
        let task = Task.detached(priority: .userInitiated) { () -> ([QuickVideoItem], String)? in
            let assets = loadAssets()
            var items: [QuickVideoItem] = []
            items.reserveCapacity(assets.count)
            for asset in assets {
                if Task.isCancelled { return nil }
                items.append(Self.item(for: asset))
            }
            return (items, Self.dateLine(assets.compactMap(\.creationDate)))
        }
        loadTask = task
        guard let read = await task.value, !isClosed else { return }
        items = read.0
        dateLine = read.1
        await rebuild()
    }

    func setLength(_ value: QuickVideoLength) {
        guard value != length else { return }
        length = value
        scheduleRebuild()
    }

    func setAspect(_ value: VideoAspect) {
        // Stored even when it matches the derived one: a later Length change
        // must not re-derive it away from what the user picked.
        guard value != aspect else { return }
        let changes = value != effectiveAspect
        aspect = value
        guard changes else { return }
        scheduleRebuild()
    }

    func setMusic(_ value: Music) async {
        guard value != requestedMusic, !isClosed else { return }
        requestedMusic = value
        musicToken += 1
        let token = musicToken
        switch value {
        case .none:
            song = nil
        case .imported(let track):
            let picked = await Self.song(for: track, cache: dependencies.videoStudio.audioAnalysis)
            // Another choice, or Back, came while the song was read.
            guard token == musicToken, !isClosed else { return }
            guard let picked else {
                errorMessage = String(localized: "This song can't be read. Choose another one.")
                return
            }
            song = picked
        }
        music = value
        scheduleRebuild()
    }

    func setExternalDisplay(_ isOn: Bool) {
        guard isOn != isOnExternalDisplay else { return }
        isOnExternalDisplay = isOn
        // An export in flight keeps the ratio it started with.
        guard !isExporting else { return }
        studio?.setAspect(playingAspect)
    }

    /// Export writes the Aspect row's ratio, whatever the TV shows.
    func prepareExport() {
        studio?.setAspect(effectiveAspect)
    }

    /// The export ended (saved, failed or cancelled): back to the TV's ratio.
    func exportEnded() {
        studio?.setAspect(playingAspect)
    }

    /// A choice is waiting for its build, or the build runs: what plays is
    /// not what the user picked yet.
    var isChangePending: Bool { isBuilding || pendingBuild != nil }

    /// Choices made in a row build once, 0.3 s after the last (§3).
    private func scheduleRebuild() {
        pendingBuild?.cancel()
        pendingBuild = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.pendingBuild = nil
            await self?.rebuild()
        }
    }

    /// Files import: kept in My Music like the Studio's import.
    func importMusic(from url: URL, into store: ImportedMusicStore) async {
        do {
            let track = try store.add(from: url)
            await setMusic(.imported(track))
        } catch {
            errorMessage = String(localized: "This song can't be read. Choose another one.")
        }
    }

    /// Back: nothing is kept (§5).
    func close() {
        isClosed = true
        generation += 1
        loadTask?.cancel()
        pendingBuild?.cancel()
        loadingStudio?.close()
        loadingStudio = nil
        retireStudio()
    }

    /// The playing project goes: the external screen lets go of it first
    /// (it may keep the last frame), then the model releases its player.
    private func retireStudio() {
        if let studio {
            dependencies.externalDisplay.closeStudio(studio, projectId: studio.creationID)
            studio.close()
        }
        studio = nil
    }

    // MARK: - Edit in Studio

    /// The project as a draft in Video Projects, for the Studio to open.
    /// Export landed in Photos: one Video Projects row, already exported
    /// (FS-12.19 §5). Never fails the export — the video is saved.
    func recordExport(assetID: String) {
        // Exporting again updates the same row, as in the Studio.
        guard let studio, let creation = try? Creation.video(
            recipe: storedRecipe(studio), assetId: assetID, id: exportID,
            exportedAt: Int(Date.now.timeIntervalSince1970)
        ) else { return }
        try? dependencies.creations.upsert(creation)
    }

    /// The project as kept: the Aspect row's ratio, not the TV's 16:9.
    private func storedRecipe(_ studio: VideoStudioModel) -> VideoProjectRecipe {
        var recipe = studio.recipe
        recipe.aspect = effectiveAspect
        return recipe
    }

    func saveDraftForStudio() throws -> Creation? {
        guard let studio else { return nil }
        let creation = try Creation.video(recipe: storedRecipe(studio), assetId: nil)
        try dependencies.creations.saveDraft(creation)
        close()
        return creation
    }

    // MARK: - Building

    private func rebuild() async {
        guard !isClosed else { return }
        generation += 1
        let current = generation
        isBuilding = true
        hasFailed = false
        // The Studio service has one session: the playing project goes
        // before the next one loads, or closing it would tear the new one down.
        retireStudio()
        loadingStudio?.close()
        loadingStudio = nil
        let request = QuickVideoRequest(
            items: items,
            songs: song.map { [$0] } ?? [],
            length: length,
            aspect: aspect,
            reducesMotion: UIAccessibility.isReduceMotionEnabled
        )
        let plan = await Task.detached(priority: .userInitiated) {
            // Look-alikes: frames shot under 3 s apart in the same
            // orientation (Vision prints are left for later — §10).
            QuickVideoGenerator.plan(request, lookAlike: QuickVideoGenerator.sameMoment)
        }.value
        guard current == generation, !isClosed else { return }
        guard !plan.recipe.clips.isEmpty else {
            isBuilding = false
            hasFailed = true
            return
        }
        var recipe = plan.recipe
        recipe.overlays = QuickVideoGenerator.titleOverlays(title: title, dates: dateLine)
        let model: VideoStudioModel
        do {
            model = VideoStudioModel(
                photos: [],
                mode: .multiClip,
                service: dependencies.videoStudio,
                photoLibrary: dependencies.photoLibrary,
                overlayFontRecents: dependencies.overlayFontRecents,
                overlayImages: dependencies.overlayImages,
                creationStore: nil,
                restoring: try Creation.video(recipe: recipe, assetId: nil)
            )
        } catch {
            isBuilding = false
            hasFailed = true
            return
        }
        dependencies.videoStudio.originalFetcher = dependencies.originalFetcher
        loadingStudio = model
        await model.load()
        // Superseded: the newer build already closed this one.
        guard current == generation, !isClosed else { return }
        loadingStudio = nil
        if case .failed = model.phase {
            model.close()
            isBuilding = false
            hasFailed = true
            return
        }
        model.setAspect(isOnExternalDisplay ? .r16x9 : recipe.aspect)
        studio = model
        self.plan = plan
        isBuilding = false
        model.seek(to: 0)
        model.togglePlayback()
    }

    // MARK: - Inputs

    nonisolated private static func item(for asset: PHAsset) -> QuickVideoItem {
        QuickVideoItem(
            assetID: asset.localIdentifier,
            kind: asset.mediaType == .video ? .video : .photo,
            creationDate: asset.creationDate?.timeIntervalSince1970,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            isFavorite: asset.isFavorite,
            burstID: asset.burstIdentifier,
            sourceDuration: asset.mediaType == .video ? asset.duration : nil
        )
    }

    /// "Nov 3 – 28, 2026", or one day.
    nonisolated private static func dateLine(_ dates: [Date]) -> String {
        guard let first = dates.min(), let last = dates.max() else { return "" }
        let calendar = Calendar.current
        if calendar.isDate(first, inSameDayAs: last) {
            return first.formatted(.dateTime.month(.abbreviated).day().year())
        }
        return (first..<last).formatted(.interval.month(.abbreviated).day().year())
    }

    private static func song(for track: ImportedMusicTrack, cache: AudioAnalysisCache) async -> QuickVideoSong? {
        let asset = AVURLAsset(url: track.url)
        guard let duration = try? await asset.load(.duration).seconds, duration > 0 else { return nil }
        let analysis = (try? await MusicBeatAnalyzer(cache: cache).analysis(for: track.url))
            ?? BeatAnalysis(bpm: 0, beats: [], downbeatPhase: 0, confidence: 0)
        return QuickVideoSong(
            source: .imported(url: track.url, displayName: track.displayName),
            duration: duration,
            analysis: analysis
        )
    }
}
