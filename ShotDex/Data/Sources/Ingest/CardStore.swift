import Foundation
import Observation

/// A memory card ShotDex has been shown once (FS-20 §4, AC-20): its folder
/// in Files, kept as a bookmark, known again by its volume when it is
/// plugged back in — no picker the second time.
struct RememberedCard: Codable, Equatable, Identifiable, Sendable {
    /// The volume UUID, or the folder's path when the volume has none.
    var id: String
    var name: String
    var bookmark: Data
}

/// The cards ShotDex remembers and which are plugged in right now (FS-20
/// §4, plan K4): while the app is active it looks every second, so a card's
/// row shows up in Sources within 2 s, without opening anything (AC-19).
@MainActor
@Observable
final class CardStore {
    private(set) var remembered: [RememberedCard] = []
    /// Plugged in and readable, by card id.
    private(set) var connected: [String: URL] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// Cameras on the cable (FS-20 §4): a second way in, beside the cards
    /// picked once in Files or a panel.
    let cameras: CameraBrowser

    static let limit = 5

    init(defaults: UserDefaults = .standard, cameras: CameraBrowser = CameraBrowser()) {
        self.defaults = defaults
        self.cameras = cameras
        if let data = defaults.data(forKey: SettingsKeys.ingestCards),
           let decoded = try? JSONDecoder().decode([RememberedCard].self, from: data) {
            remembered = decoded
        }
    }

    /// Every card with a row in Sources now: the folder cards plugged in,
    /// newest pick first, then the cameras on the cable.
    var connectedCards: [RememberedCard] { remembered.filter { connected[$0.id] != nil } + cameraCards }

    /// The cameras that get a row (`CameraRoster.visible`): a card already
    /// here as a folder card is not listed again. A camera is never
    /// remembered — its row lives as long as the cable — so its
    /// `RememberedCard` has no bookmark and is never written down.
    var cameraCards: [RememberedCard] {
        let folders = remembered.compactMap { card in
            connected[card.id].map { CameraRoster.FolderCard(name: card.name, path: $0.standardizedFileURL.path) }
        }
        return CameraRoster.visible(cameras.devices, folderCards: folders).map {
            RememberedCard(id: CameraRoster.cardID($0.id), name: $0.name, bookmark: Data())
        }
    }

    /// Plugged in now, either way.
    func isConnected(_ id: String) -> Bool {
        connected[id] != nil || cameraCards.contains { $0.id == id }
    }

    /// How an import reads the card: its folder, or the camera.
    func source(for id: String) -> IngestCardSource? {
        if let root = connected[id] { return .folder(root) }
        guard let deviceID = CameraRoster.deviceID(id), cameraCards.contains(where: { $0.id == id }),
              let reader = cameras.reader(for: deviceID) else { return nil }
        return .camera(reader)
    }

    /// A camera's row says "Camera"; a card the system shows as a camera
    /// is still a memory card.
    func isCameraDevice(_ id: String) -> Bool {
        guard let deviceID = CameraRoster.deviceID(id) else { return false }
        return cameras.devices.first { $0.id == deviceID }.map { !$0.isMassStorage } ?? false
    }

    /// A camera that says it can let its card go (FS-20 AC-18).
    func canEjectCamera(_ id: String) -> Bool {
        guard let deviceID = CameraRoster.deviceID(id) else { return false }
        return cameras.devices.first { $0.id == deviceID }?.canEject ?? false
    }

    /// Mac: where a card the system shows as a camera is mounted — ejected
    /// like a volume, so it leaves Finder too.
    func cameraVolumePath(_ id: String) -> String? {
        guard let deviceID = CameraRoster.deviceID(id) else { return nil }
        return cameras.devices.first { $0.id == deviceID }?.volumePath
    }

    func ejectCamera(_ id: String) async -> Bool {
        guard canEjectCamera(id), let deviceID = CameraRoster.deviceID(id) else { return false }
        return await cameras.eject(deviceID)
    }

    /// Choose Card…: the folder picked in Files — the card's root.
    @discardableResult
    func remember(_ url: URL) throws -> RememberedCard {
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
        let card = try Self.card(for: url)
        remembered.removeAll { $0.id == card.id }
        remembered.insert(card, at: 0)
        if remembered.count > Self.limit { remembered.removeLast(remembered.count - Self.limit) }
        persist()
        refresh()
        return card
    }

    static func card(for url: URL) throws -> RememberedCard {
        let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeNameKey, .volumeIsInternalKey])
        // A card is a volume of its own; a test card is a folder on this device.
        let isVolume = values?.volumeIsInternal == false
        let id = isVolume ? (values?.volumeUUIDString ?? url.standardizedFileURL.path) : url.standardizedFileURL.path
        let name = isVolume ? (values?.volumeName ?? url.lastPathComponent) : url.lastPathComponent
        return RememberedCard(id: id, name: name, bookmark: try SourceBookmark.make(for: url))
    }

    /// Which remembered cards open now.
    func refresh() {
        var found: [String: URL] = [:]
        var seen: Set<String> = []
        var duplicates: [String] = []
        var renewed = false
        for card in remembered {
            var isStale = false
            // The Mac keeps a security-scoped bookmark: the card opens again after a relaunch.
            guard let url = try? SourceBookmark.resolve(card.bookmark, isStale: &isStale) else { continue }
            // A remounted card can leave the bookmark stale: renew it while it still resolves.
            if isStale, let index = remembered.firstIndex(where: { $0.id == card.id }),
               let fresh = try? SourceBookmark.make(for: url) {
                remembered[index].bookmark = fresh
                renewed = true
            }
            let isAccessing = url.startAccessingSecurityScopedResource()
            defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
            guard (try? url.checkResourceIsReachable()) == true else { continue }
            // One folder picked twice (or its app container moved) is one card.
            guard seen.insert(url.standardizedFileURL.path).inserted else {
                duplicates.append(card.id)
                continue
            }
            found[card.id] = url
        }
        if !duplicates.isEmpty {
            remembered.removeAll { duplicates.contains($0.id) }
        }
        if !duplicates.isEmpty || renewed { persist() }
        if found != connected { connected = found }
    }

    func forget(_ card: RememberedCard) {
        remembered.removeAll { $0.id == card.id }
        connected[card.id] = nil
        persist()
    }

    /// Every second while the app is in front (plan K4).
    func startWatching() {
        cameras.start()
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stopWatching() {
        cameras.stop()
        watch?.cancel()
        watch = nil
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(remembered) else { return }
        defaults.set(data, forKey: SettingsKeys.ingestCards)
    }

    #if DEBUG
    /// `-ShotDexSeedCard EOS_DIGITAL`: remembers Documents/EOS_DIGITAL of
    /// the app's own container as a card — the pick a UI script cannot make
    /// in Files, which runs outside the app.
    static let seedArgument = "-ShotDexSeedCard"

    func seedIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: Self.seedArgument), index + 1 < arguments.count,
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let folder = documents.appendingPathComponent(arguments[index + 1], isDirectory: true)
        refresh()
        guard FileManager.default.fileExists(atPath: folder.path),
              !connected.values.contains(where: { $0.standardizedFileURL.path == folder.standardizedFileURL.path }) else { return }
        _ = try? remember(folder)
    }
    #endif
}

/// The card import settings, in the app's settings (FS-20 §9).
enum IngestSettingsStore {
    static func load(_ defaults: UserDefaults = .standard) -> IngestSettings {
        guard let data = defaults.data(forKey: SettingsKeys.ingestSettings),
              let settings = try? JSONDecoder().decode(IngestSettings.self, from: data) else { return IngestSettings() }
        return settings
    }

    static func save(_ settings: IngestSettings, _ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: SettingsKeys.ingestSettings)
    }
}
