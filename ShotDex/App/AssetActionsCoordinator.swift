import CoreLocation
import Photos
import SwiftUI
import UIKit

/// The library mutations that every photo surface offers — favorite, hide,
/// capture-date and location correction, copy to the pasteboard — in one place,
/// together with the sheets two of them need.
///
/// Library, Album Detail, Smart Album Detail, On This Day and the detail viewer
/// all trigger the same actions on the same kind of payload (a set of asset
/// ids), so they share one coordinator instead of each re-implementing the
/// PhotoKit call, the progress flag and the error alert. Presentation state
/// lives here; a host attaches the actual sheets with `.assetActionHost(_:)`.
///
/// Several hosts exist because a sheet can only be presented from a view that is
/// not already presenting one — `RootTabView` covers every grid in its window,
/// `PhotoDetailScreen` (a `fullScreenCover`) covers itself, and a sheet over the
/// viewer gets an `AssetActionScope`. Screens read the coordinator of the host
/// above them from `\.assetActions`, never from `AppDependencies`.
@MainActor
@Observable
final class AssetActionsCoordinator {
    /// Asks the host to show the capture-date editor.
    struct DateRequest: Identifiable {
        let id = UUID()
        let assets: [PHAsset]
        /// Seed for the picker: the earliest capture date in the selection, or
        /// now when none of them carry one.
        var seed: Date {
            assets.compactMap(\.creationDate).min() ?? Date()
        }
    }

    /// Asks the host to show the location editor.
    struct LocationRequest: Identifiable {
        let id = UUID()
        let assets: [PHAsset]
        /// Seed for the map pin: the first coordinate in the selection.
        var seed: CLLocationCoordinate2D? {
            assets.compactMap(\.location).first?.coordinate
        }
    }

    /// Read by the host so the album picker can reuse the same service.
    let photoLibrary: PhotoLibraryService
    /// PhotoKit is the source of truth, but the grid's filters, sort, date
    /// sections and statistics all read the local index — so every mutation
    /// mirrors itself into the index rather than waiting for the next run.
    private let metadataStore: MetadataStore
    /// Records shares for the Recently Shared collection. Optional so the
    /// viewer's own coordinator can share the one store.
    private let recentActivity: RecentActivityStore?
    /// The Share modal (FS-02.06 §9); nil in previews, which then share
    /// the way a lazy share would with no modal to show.
    private let originalDownloads: OriginalDownloadModel?
    /// RAWs this iOS build can't read: their share offers no JPEG.
    private let unsupportedRAW: UnsupportedRAWIndex?

    /// Stars and flags for the tile menu's Rating ▸ / Flag ▸ and the
    /// selection's ⋯ (FS-01.12). Set by the composition root.
    @ObservationIgnored var photoMarks: PhotoMarks?

    var dateRequest: DateRequest?
    var locationRequest: LocationRequest?
    /// Album picker raised from a tile's context menu. The selection bar keeps
    /// its own copy because it also has to leave selection mode afterwards.
    var addToCollectionRequest: AddToCollectionPresentation?
    var errorMessage: String?
    /// Short confirmation for actions with no visible result of their own
    /// (Copy, Hide). Cleared by the host after it fades.
    var toastMessage: String?
    private(set) var isWorking = false

    init(
        photoLibrary: PhotoLibraryService,
        metadataStore: MetadataStore,
        recentActivity: RecentActivityStore? = nil,
        originalDownloads: OriginalDownloadModel? = nil,
        unsupportedRAW: UnsupportedRAWIndex? = nil
    ) {
        self.photoLibrary = photoLibrary
        self.metadataStore = metadataStore
        self.recentActivity = recentActivity
        self.originalDownloads = originalDownloads
        self.unsupportedRAW = unsupportedRAW
    }

    // MARK: Favorite

    /// Whether every asset in `ids` is already a favorite — drives the menu
    /// label ("Favorite" vs "Unfavorite") the way Photos flips it.
    func areAllFavorites(ids: [String]) -> Bool {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        return !assets.isEmpty && assets.allSatisfy(\.isFavorite)
    }

    /// Favorites the whole selection, or un-favorites it when every asset is
    /// already a favorite.
    func toggleFavorite(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        let makeFavorite = !assets.allSatisfy(\.isFavorite)
        perform {
            try await self.photoLibrary.setFavorite(makeFavorite, for: assets)
            self.mirrorFavorite(makeFavorite, ids: ids)
        }
    }

    func setFavorite(_ isFavorite: Bool, ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        perform {
            try await self.photoLibrary.setFavorite(isFavorite, for: assets)
            self.mirrorFavorite(isFavorite, ids: ids)
        }
    }

    private func mirrorFavorite(_ isFavorite: Bool, ids: [String]) {
        for id in ids {
            try? metadataStore.updateFavorite(assetId: id, isFavorite: isFavorite)
        }
        photoLibrary.publishAppCreatedAsset()
    }

    // MARK: Hide

    /// Hide by where a photo lives (FS-19.04 §3); nil in previews, which
    /// keep the Photos-only toggle. Set by the composition root.
    @ObservationIgnored var hideService: HideService?
    /// Tells the grids that ShotDex hid photos — no PhotoKit change comes
    /// for a copy flag.
    @ObservationIgnored var onHiddenInShotDex: (() -> Void)?
    /// Photos that left the user's view — hidden or moved to Recently
    /// Deleted. The external screen drops them (FS-26 §4). Set by the
    /// composition root.
    @ObservationIgnored var onPhotosWithdrawn: (([String]) -> Void)?

    /// The Hide rows for a selection: plain Hide, or Hide in Photos and Hide
    /// in ShotDex Only once any photo is in Photos and somewhere else.
    func hideCommands(ids: [String]) -> [HideCommand] {
        guard let hideService, !ids.isEmpty else { return [.hide] }
        return (try? hideService.commands(for: ids)) ?? [.hide]
    }

    func hide(_ command: HideCommand, ids: [String]) {
        guard let hideService else { return toggleHidden(ids: ids) }
        perform {
            // Off the external screen before the hide is even written: a
            // failed hide leaves it black, never the other way round.
            self.onPhotosWithdrawn?(ids)
            try await hideService.run(command, photoIds: ids)
            self.onHiddenInShotDex?()
            self.toastMessage = ids.count == 1 ? "Photo Hidden" : "\(ids.count) Photos Hidden"
        }
    }

    func areAllHidden(ids: [String]) -> Bool {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        return !assets.isEmpty && assets.allSatisfy(\.isHidden)
    }

    /// Hides the selection, or unhides it when everything is already hidden.
    func toggleHidden(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        let hide = !assets.allSatisfy(\.isHidden)
        perform {
            if hide { self.onPhotosWithdrawn?(assets.map(\.localIdentifier)) }
            try await self.photoLibrary.setHidden(hide, for: assets)
            self.toastMessage = hide
                ? (assets.count == 1 ? "Photo Hidden" : "\(assets.count) Photos Hidden")
                : (assets.count == 1 ? "Photo Unhidden" : "\(assets.count) Photos Unhidden")
        }
    }

    // MARK: Capture date / location

    func presentAdjustDate(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        dateRequest = DateRequest(assets: assets)
    }

    func presentAddToCollection(ids: [String]) {
        guard !ids.isEmpty else { return }
        addToCollectionRequest = AddToCollectionPresentation(photoIds: ids)
    }

    func presentAdjustLocation(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        locationRequest = LocationRequest(assets: assets)
    }

    /// Applies the date picked in the sheet.
    ///
    /// One photo takes the value as-is. A selection keeps its internal spacing
    /// and shifts as a block by the delta from its earliest photo, which is what
    /// Photos does when several are adjusted at once.
    func applyDate(_ date: Date, to request: DateRequest) {
        let assets = request.assets
        let ids = assets.map(\.localIdentifier)
        perform {
            if assets.count == 1 {
                try await self.photoLibrary.setCreationDate(date, for: assets)
                try? self.metadataStore.updateCreationDate(assetIds: ids, date: date)
            } else {
                let delta = date.timeIntervalSince(request.seed)
                try await self.photoLibrary.shiftCreationDates(by: delta, for: assets)
                try? self.metadataStore.shiftCreationDates(assetIds: ids, by: delta)
            }
            self.photoLibrary.publishAppCreatedAsset()
        }
    }

    func applyLocation(_ coordinate: CLLocationCoordinate2D?, to request: LocationRequest) {
        let assets = request.assets
        let location = coordinate.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
        }
        perform {
            try await self.photoLibrary.setLocation(location, for: assets)
            try? self.metadataStore.updateLocation(
                assetIds: assets.map(\.localIdentifier),
                latitude: coordinate?.latitude,
                longitude: coordinate?.longitude
            )
            self.photoLibrary.publishAppCreatedAsset()
        }
    }

    // MARK: Pasteboard

    /// Puts the asset's full-size image on the general pasteboard, the way the
    /// Photos context menu's "Copy" does. iCloud originals are downloaded.
    func copyToPasteboard(id: String) {
        guard let asset = PhotoLibraryService.fetchAssets(ids: [id]).first else { return }
        perform {
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.deliveryMode = .highQualityFormat
            let data: Data? = await withCheckedContinuation { continuation in
                PHImageManager.default().requestImageDataAndOrientation(
                    for: asset,
                    options: options
                ) { data, _, _, _ in continuation.resume(returning: data) }
            }
            guard let data, let image = UIImage(data: data) else {
                throw AssetActionError.copyFailed
            }
            UIPasteboard.general.image = image
            self.toastMessage = "Copied"
        }
    }

    // MARK: Share / delete / duplicate

    /// Raises the system share sheet at once, the same way the selection
    /// bar's Share does: nothing is downloaded until a destination asks,
    /// then the Share modal shows the iCloud download (FS-02.06 §9).
    func share(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else {
            // Only folder and server photos: each shares its file, the way
            // the viewer shares one.
            let library = photoLibrary, queries = LibraryQueries(database: metadataStore.database)
            Task { await PhotoShareSheet.shareFiles(of: ids, photoLibrary: library, queries: queries) }
            return
        }
        recentActivity?.recordShared(ids)
        let downloads = originalDownloads
        let unreadable = unsupportedRAW?.assetIds ?? []
        Task { await PhotoShareSheet.share(assets: assets, downloads: downloads, unreadableRAW: unreadable) }
    }

    /// Moves assets to Recently Deleted. PhotoKit raises its own confirmation,
    /// and declining it is a cancel rather than an error.
    func delete(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        perform {
            try await self.photoLibrary.deleteAssetsCheckingServer(assets)
            self.onPhotosWithdrawn?(ids)
        }
    }

    func duplicate(ids: [String]) {
        let assets = PhotoLibraryService.fetchAssets(ids: ids)
        guard !assets.isEmpty else { return }
        perform {
            _ = try await self.photoLibrary.duplicateAssets(assets)
            self.photoLibrary.publishAppCreatedAsset()
        }
    }

    // MARK: Plumbing

    private func perform(_ work: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await work()
            } catch {
                // PhotoKit raises this when the user declines its own
                // confirmation sheet; that is a cancel, not a failure.
                let nsError = error as NSError
                let cancelled = nsError.domain == PHPhotosErrorDomain
                    && nsError.code == PHPhotosError.userCancelled.rawValue
                if !cancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

enum AssetActionError: LocalizedError {
    case copyFailed

    var errorDescription: String? {
        switch self {
        case .copyFailed: "Couldn't copy this photo."
        }
    }
}

// MARK: - Host

extension View {
    /// Attaches the sheets, error alert and confirmation toast the coordinator
    /// drives. Applied by every surface that can present over the user's current
    /// context: the root tab view for the grids, the detail viewer for itself.
    ///
    /// Also publishes `coordinator` as `\.assetActions` to everything under
    /// it, so a screen triggers actions on the coordinator whose sheets are
    /// actually attached above it.
    func assetActionHost(_ coordinator: AssetActionsCoordinator) -> some View {
        modifier(AssetActionHost(coordinator: coordinator))
            .environment(\.assetActions, coordinator)
    }
}

extension EnvironmentValues {
    /// The coordinator of the nearest `.assetActionHost(_:)` above this view —
    /// the one screens must send favorite / hide / date / location / add to
    /// collection to. A window's root hosts its own (see
    /// `AppDependencies.assetActions`), so a screen that reached for the shared
    /// instance instead raised sheets nothing presented. Nil with no host above
    /// (previews); the selection menu then leaves those rows out.
    @Entry var assetActions: AssetActionsCoordinator? = nil
}

/// A coordinator and host of its own for content presented where no existing
/// host can reach: a sheet over the detail viewer, which the root cannot
/// present over (the viewer is a cover) and the viewer cannot either (it is
/// already presenting this sheet).
struct AssetActionScope<Content: View>: View {
    @State private var coordinator: AssetActionsCoordinator
    private let content: Content

    init(dependencies: AppDependencies, @ViewBuilder content: () -> Content) {
        _coordinator = State(initialValue: dependencies.makeAssetActions())
        self.content = content()
    }

    var body: some View {
        content.assetActionHost(coordinator)
    }
}

private struct AssetActionHost: ViewModifier {
    @Bindable var coordinator: AssetActionsCoordinator

    func body(content: Content) -> some View {
        content
            .sheet(item: $coordinator.dateRequest) { request in
                AdjustDateTimeSheet(request: request) { date in
                    coordinator.applyDate(date, to: request)
                }
            }
            .sheet(item: $coordinator.addToCollectionRequest) { request in
                AddToCollectionSheet(
                    photoIds: request.photoIds,
                    assets: request.assets,
                    photoLibrary: coordinator.photoLibrary,
                    onAdded: {}
                )
            }
            .sheet(item: $coordinator.locationRequest) { request in
                AdjustLocationSheet(request: request) { coordinate in
                    coordinator.applyLocation(coordinate, to: request)
                }
            }
            .alert(
                "Couldn't Update Photos",
                isPresented: Binding(
                    get: { coordinator.errorMessage != nil },
                    set: { if !$0 { coordinator.errorMessage = nil } }
                ),
                presenting: coordinator.errorMessage
            ) { _ in
                Button("OK", role: .cancel) { coordinator.errorMessage = nil }
            } message: { message in
                Text(message)
            }
            .overlay(alignment: .bottom) {
                if let toast = coordinator.toastMessage {
                    ActionToast(text: toast)
                        .padding(.bottom, 120)
                        .transition(.opacity)
                        .task(id: toast) {
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation { coordinator.toastMessage = nil }
                        }
                }
            }
            .animation(.snappy(duration: 0.2), value: coordinator.toastMessage)
    }
}
