import CoreSpotlight
import ShotDexKit
import SwiftUI

@main
struct ShotDexApp: App {
    @State private var dependencies: AppDependencies
    /// Hands the external display its own scene (FS-26); SwiftUI keeps
    /// every other scene.
    @UIApplicationDelegateAdaptor(ShotDexAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    /// The staggered catch-up passes of the current foreground (see `.active`).
    @State private var foregroundWork: Task<Void, Never>?
    init() {
        // Before anything opens a session of its own: whatever is left under
        // /tmp from a run that was force-quit or killed is ours and is dead.
        _ = TemporaryWorkspace.sweepOrphans()
        MetadataLevel.migrateLegacySharingSwitch()
        let dependencies = AppDependencies.live()
        _dependencies = State(initialValue: dependencies)
        // Before any scene connects: the external scene's delegate is made
        // by UIKit from its class and reads the model from here (FS-26).
        ExternalDisplaySceneDelegate.host = (dependencies.externalDisplay, dependencies.photoLibrary, dependencies.database, dependencies.theme)
        // BGTaskScheduler requires registration before launch finishes.
        dependencies.backgroundIndex.register()
        dependencies.backupBackground.register()
        dependencies.ingestBackground.register()
        dependencies.onServerBackground.register()
        WeatherBackgroundRefresh.register(location: dependencies.widgetLocation)
        // Same requirement: a notification tap that launched the app is
        // delivered to nobody unless the delegate is already in place.
        dependencies.onThisDayNotifications.registerDelegate()
        dependencies.resolveNewlyKnownCameras()
        dependencies.serverUploadIndex.loadIfNeeded()
        dependencies.unsupportedRAWIndex.loadIfNeeded()
        dependencies.fileServerCatalog.reload()
        dependencies.backupCoordinator.startWatching(photoLibrary: dependencies.photoLibrary)
        dependencies.onServerCheck.appBecameActive()
        // FS-27: the Transaction.updates listener goes in at launch (an Ask to
        // Buy approval or a refund that came while the app was closed).
        dependencies.purchases.start()
        // The free week's clock: AppTransaction + the Keychain (FS-27 §5).
        dependencies.access.start()
        // Work held for ShotDex Unlock runs again once it is bought (FS-27 §5).
        dependencies.startPaidWorkLock()
        // Not for a launch into the background (a background task): the
        // check is foreground work.
        if UIApplication.shared.applicationState != .background {
            dependencies.originalPresenceCheck.appBecameActive()
        }
        #if DEBUG
        // FS-19.07b §1 spikes, on a real iPhone: `-ShotDexOnServerSpike S1|S2|S4`.
        OnServerSpike.runIfAsked()
        // FS-06.10 AC-1, on a real iPhone: `-ShotDexOriginalSpike [count]`.
        OriginalPresenceSpike.runIfAsked()
        // FS-26 on a simulator, which cannot attach a display:
        // `-ShotDexFakeExternalDisplay [pip]` reports a 4K one connected.
        ExternalScreenPreview.connectFakeDisplayIfAsked(dependencies.externalDisplay)
        #endif
        // UIKit-presented controls (alerts, menus, share sheets) take the
        // window's tint; SwiftUI controls take `.tint` below.
        UIWindow.appearance().tintColor = AppAccent.uiColor
    }

    /// The app, or — `-ShotDexExternalScreenPreview` in DEBUG — what the
    /// external screen draws, for a simulator with no display attached.
    @ViewBuilder private var rootView: some View {
        #if DEBUG
        if #available(iOS 18.0, *), DesignTrial.startTab != nil {
            DesignTrialRoot()
        } else if let mode = ExternalScreenPreview.mode {
            ExternalScreenPreviewHost(mode: mode)
                .environment(dependencies.externalDisplay)
        } else {
            RootTabView()
                .overlay(alignment: .bottomTrailing) {
                    if ExternalScreenPreview.showsPictureInPicture { ExternalScreenPictureInPicture() }
                }
        }
        #else
        RootTabView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            rootView
                .tint(AppAccent.color)
                // The theme every screen reads (`\.theme`) and the appearance it
                // runs in. Darkroom (DESIGN.md §2a) is always dark: photos are
                // judged on a dark ground, and the browsing tabs match the tools.
                .theme(dependencies.theme.current)
                .environment(dependencies)
                .environment(dependencies.photoLibrary)
                .environment(dependencies.serverUploadIndex)
                .environment(dependencies.unsupportedRAWIndex)
                .environment(dependencies.photoMarks)
                .environment(dependencies.fileServerCatalog)
                .environment(dependencies.externalDisplay)
                // Full Access granted (or taken away): Show in Photos App starts
                // or says why it waits (FS-06.12 AC-11).
                .onChange(of: dependencies.photoLibrary.authorizationState) {
                    dependencies.photosAlbumSync.setNeedsSync()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        foregroundWork?.cancel()
                        foregroundWork = nil
                        dependencies.backgroundIndex.scheduleContinuationIfNeeded()
                        dependencies.backupBackground.appDidEnterBackground()
                        dependencies.ingestBackground.appDidEnterBackground()
                        dependencies.onServerCheck.appDidEnterBackground()
                        dependencies.originalPresenceCheck.appDidEnterBackground()
                        dependencies.onServerBackground.appDidEnterBackground()
                        // Widgets' weather stays fresh while the app is away (EX-02).
                        WeatherBackgroundRefresh.schedule()
                        // The free week's latest time seen, however short the visit (FS-27 §5).
                        dependencies.access.flush()
                    }
                    if phase == .active {
                        // A week that ended while away shows as ended (FS-27 §5).
                        dependencies.access.refreshClock()
                        // Widgets ask for things while the app is away — an
                        // album picked in "Edit Widget", a day that rolled
                        // over, weather gone stale. The launch `task` runs
                        // once, so coming back to the foreground is the other
                        // moment those asks can be answered.
                        Task { await dependencies.refreshWidgetSnapshot() }
                        // Looks "Add to ShotDex" left while the app was away.
                        Task { await dependencies.lookInbox.drain() }
                        // The heavy catch-up passes wait until the app has
                        // been in front for 2 s, then start one every 2 s.
                        // All at once they put six database scans of the
                        // whole library on six cores the moment the app came
                        // back, and the first taps and tab switches stuttered
                        // behind them (iPad trace 2026-11-14). Going to the
                        // background again before they start cancels them.
                        foregroundWork?.cancel()
                        foregroundWork = Task { @MainActor in
                            let steps: [@MainActor () -> Void] = [
                                // Files added to a folder source while ShotDex
                                // was away: read now, no Re-index (FS-19.01 §5).
                                { Task { await dependencies.sources.readAll() } },
                                // Whether Photos items are on the servers, from
                                // where the last pass stopped (FS-19.07 §6).
                                { dependencies.onServerCheck.appBecameActive() },
                                // New and changed Photos items: are their
                                // originals here (FS-06.10 §4)?
                                { dependencies.originalPresenceCheck.appBecameActive() },
                                // Backups catch up on what arrived while away (FS-22.02 §1).
                                { dependencies.backupCoordinator.appBecameActive() },
                                // Show in Photos App: changes made while away (FS-06.12 §4).
                                { dependencies.photosAlbumSync.setNeedsSync() },
                                // Event Albums: photos taken while away (FS-25.02 §4).
                                { dependencies.eventAlbumsAutoUpdate.setNeedsUpdate() },
                            ]
                            for step in steps {
                                try? await Task.sleep(for: .seconds(2))
                                guard !Task.isCancelled else { return }
                                step()
                            }
                        }
                    }
                }
                // A tapped Spotlight result arrives as a user activity rather
                // than an intent, so it is translated into the same request an
                // intent would have made.
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let identifier = activity.userInfo?[
                        CSSearchableItemActivityIdentifier
                    ] as? String,
                        let request = SpotlightIndexer.request(
                            forSpotlightIdentifier: identifier
                        )
                    else { return }
                    IntentRouter.shared.request(request)
                }
                // A photo handed over from another device. The payload is a
                // cloud identifier, so it has to be translated into this
                // device's own before anything can be opened.
                .onContinueUserActivity(HandoffActivity.viewPhoto) { activity in
                    Task {
                        guard let local = await HandoffActivity.localIdentifier(from: activity)
                        else { return }
                        IntentRouter.shared.request(.photo(assetId: local))
                    }
                }
                // A widget tap. The URL is built by `WidgetDeepLink` in the
                // widget process and parsed by the same type here, so the two
                // cannot drift apart.
                .onOpenURL { url in
                    // A look opened from AirDrop, Files, Messages or Mail.
                    if url.isFileURL {
                        Task { await dependencies.lookInbox.receive(url) }
                        return
                    }
                    guard let link = WidgetDeepLink(url: url) else { return }
                    switch link {
                    case .onThisDay(let dayKey):
                        guard let date = WidgetSharedContainer.date(fromDayKey: dayKey) else { return }
                        IntentRouter.shared.request(.onThisDay(date: date))
                    case .photo(let assetId, let opensEditor):
                        IntentRouter.shared.request(
                            .photo(assetId: assetId, opensEditor: opensEditor)
                        )
                    case .widgetSettings:
                        IntentRouter.shared.request(.widgetSettings)
                    }
                }
                .task {
                    // Flags and pending stars, for the grid's glyphs (FS-01.12 §4).
                    await dependencies.photoMarks.loadIfNeeded()
                    // A look still waiting from a launch that ended mid-import.
                    await dependencies.lookInbox.drain()
                    // Cheap: a few SELECT DISTINCTs and one Spotlight write.
                    await dependencies.backfillMediaSubtypes()
                    // Edited / burst for the smart album's Photo condition (FS-06.08 §3c).
                    await dependencies.backfillPhotoKindFacts()
                    // iOS 27: Photos' star ratings into the filter column.
                    await dependencies.backfillRatings()
                    // …and the stars set below iOS 27 move into Photos, once.
                    await dependencies.ratingMigration.runIfNeeded()
                    // Cameras this iOS build has not judged yet (FS-03.04b §2).
                    dependencies.unsupportedRAWIndex.runPass()
                    await dependencies.spotlight.reindex()
                    await dependencies.refreshWidgetSnapshot()
                }
        }
        // The iPad frame's menu bar (FS-21.01 §7): ShotDex · File · Edit ·
        // View · Image · Go · Window · Help. Then the Video Studio's keys,
        // while the studio is open (FS-12.17b §4).
        .commands {
            ShellCommands()
            VideoStudioCommands()
        }
    }
}
