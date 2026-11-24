import Foundation
import ImageCaptureCore
import ImageIO
import Observation

/// Cameras on the cable (FS-20 §4): the system's camera access
/// (ImageCaptureCore) — a USB camera, and a card that the system shows as a
/// camera because it has a `DCIM` folder. Watches while asked to; opens a
/// camera only when its Import page reads it.
///
/// The rules — which device gets a row, how a read becomes a card read —
/// live in `CameraRoster` and `CameraCardReader`, tested without a camera;
/// this type only talks to the framework. Needs a real camera to run
/// (FS-20 AC-19 camera half, AC-18 camera eject: row 30).
@MainActor
@Observable
final class CameraBrowser {
    /// Every camera the system reports now, before `CameraRoster` filters.
    private(set) var devices: [CameraDeviceInfo] = []
    @ObservationIgnored private var cameras: [String: ICCameraDevice] = [:]
    @ObservationIgnored private var transports: [String: ImageCaptureTransport] = [:]
    @ObservationIgnored private var browser: ICDeviceBrowser?
    @ObservationIgnored private lazy var relay = CameraBrowserRelay(owner: self)

    nonisolated init() {}

    func start() {
        guard browser == nil else { return }
        let browser = ICDeviceBrowser()
        browser.delegate = relay
        // Cameras on this device's own ports; nothing on the network.
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(
            rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue
        )!
        browser.start()
        self.browser = browser
    }

    func stop() {
        browser?.stop()
        browser?.delegate = nil
        browser = nil
        // An import in hand keeps its transport (its session, and the
        // device's delegate): stopping the watch is not the camera going.
        transports = transports.filter { !$0.value.isDead }
        cameras = [:]
        devices = []
    }

    /// The camera's reader, opened the first time its page asks; a camera
    /// whose session closed (asleep, switched off and on) gets a fresh one.
    func reader(for deviceID: String) -> CameraCardReader? {
        // One live transport per device: a second would take the device's
        // delegate, and with it the unplug news, from a running import.
        if let transport = transports[deviceID], !transport.isDead { return CameraCardReader(transport: transport) }
        guard let device = cameras[deviceID] else { return nil }
        let transport = ImageCaptureTransport(device: device, deviceID: deviceID, authorize: { [weak self] in
            await self?.authorizeContents() ?? false
        })
        transports[deviceID] = transport
        return CameraCardReader(transport: transport)
    }

    /// Eject (FS-20 AC-18): the camera lets its card go, or the card reader
    /// its card. False when the device refused or is gone.
    func eject(_ deviceID: String) async -> Bool {
        guard let reader = reader(for: deviceID) else { return false }
        return await reader.eject()
    }

    /// iOS asks once before an app reads a camera's files; the Mac does not.
    private func authorizeContents() async -> Bool {
        #if os(iOS)
        // The answer is the app's, not the watch's: asked even while the watch is stopped.
        let browser = self.browser ?? ICDeviceBrowser()
        if browser.contentsAuthorizationStatus == .authorized { return true }
        let call = OnceCall<Bool>()
        return (try? await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                call.install(continuation)
                browser.requestContentsAuthorization { call.finish(.success($0 == .authorized)) }
            }
        } onCancel: {
            call.finish(.success(false))
        }) ?? false
        #else
        return true
        #endif
    }

    fileprivate func added(_ device: ICDevice) {
        guard let camera = device as? ICCameraDevice, let id = camera.uuidString else { return }
        cameras[id] = camera
        publish()
    }

    fileprivate func removed(_ device: ICDevice) {
        guard let id = device.uuidString else { return }
        cameras[id] = nil
        transports.removeValue(forKey: id)?.markRemoved()
        publish()
    }

    fileprivate func changed() { publish() }

    private func publish() {
        let found = cameras.map { id, camera in Self.info(id: id, camera) }.sorted { $0.id < $1.id }
        if found != devices { devices = found }
    }

    private static func info(id: String, _ camera: ICCameraDevice) -> CameraDeviceInfo {
        let transport = camera.transportType ?? ""
        #if os(macOS)
        let isMassStorage = transport == ICDeviceTransport.transportTypeMassStorage.rawValue
        let volumePath = camera.mountPoint
        #else
        let isMassStorage = transport == ICDeviceTransport.transportTypeMassStorage.rawValue
            || transport == ICDeviceTransport.transportTypeExFAT.rawValue
        let volumePath: String? = nil
        #endif
        return CameraDeviceInfo(
            id: id,
            name: camera.name ?? String(localized: "Camera", comment: "Card import: a camera on the cable that gives no name"),
            isMassStorage: isMassStorage,
            volumePath: volumePath,
            canEject: camera.capabilities.contains(ICDeviceCapability.canEjectOrDisconnect.rawValue),
            isAccessRestricted: camera.isAccessRestrictedAppleDevice
        )
    }
}

/// The browser's delegate: the framework calls it on the main thread; the
/// browser is told on the main actor either way.
private final class CameraBrowserRelay: NSObject, ICDeviceBrowserDelegate {
    weak var owner: CameraBrowser?

    init(owner: CameraBrowser) { self.owner = owner }

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        onMain { [weak self] in self?.owner?.added(device) }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        onMain { [weak self] in self?.owner?.removed(device) }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, deviceDidChangeName device: ICDevice) {
        onMain { [weak self] in self?.owner?.changed() }
    }
}

private func onMain(_ body: @escaping @MainActor () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated(body)
    } else {
        DispatchQueue.main.async { MainActor.assumeIsolated(body) }
    }
}

/// One camera, read through ImageCaptureCore: a session opened on the first
/// list, the catalog awaited, each file read by offset. Every framework
/// object and request is touched on the main actor; only `Data`, sizes and
/// paths leave it. Every request waits through `PendingRequests`, so a camera
/// pulled out mid-call (when the framework may never call back) or a
/// cancelled import ends the wait instead of hanging the run.
final class ImageCaptureTransport: NSObject, CameraTransport, @unchecked Sendable {
    /// How long a catalog may sit still before the camera counts as not
    /// answering (asleep, locked, or in a USB mode that lists nothing).
    static let catalogStall: Duration = .seconds(30)

    private let device: ICCameraDevice
    private let authorize: @Sendable () async -> Bool
    private let lock = NSLock()
    /// `files`, `isRemoved` and `isCatalogComplete` are guarded by `lock`.
    private var files: [String: (file: ICCameraFile, size: Int64)] = [:]
    private var isRemoved = false
    private var isCatalogComplete = false
    private let pending = PendingRequests()

    let name: String
    let deviceID: String

    @MainActor
    init(device: ICCameraDevice, deviceID: String, authorize: @escaping @Sendable () async -> Bool) {
        self.device = device
        self.deviceID = deviceID
        self.authorize = authorize
        name = device.name ?? String(localized: "Camera", comment: "Card import: a camera on the cable that gives no name")
        super.init()
        device.delegate = self
    }

    /// Unplugged, or its session closed under us: every wait ends now.
    func markRemoved() {
        lock.withLock { isRemoved = true }
        pending.endAll()
    }

    private var removed: Bool { lock.withLock { isRemoved } }
    var isDead: Bool { removed }

    func isConnected() async -> Bool { !removed }

    /// One framework request: started on the main actor, its answer taken
    /// once — from the framework, from a cancel, or from the camera going
    /// (`whenRemoved`).
    private func request<T: Sendable>(
        whenRemoved: Result<T, Error> = .failure(CameraTransportError.disconnected),
        _ start: @escaping @MainActor (@escaping @Sendable (Result<T, Error>) -> Void) -> Void
    ) async throws -> T {
        let call = OnceCall<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                call.install(continuation)
                let token = pending.add { call.finish(whenRemoved) }
                call.onFinish = { [pending] in pending.remove(token) }
                if removed { call.finish(whenRemoved) }
                Task { @MainActor in
                    // Cancelled or unplugged before it started: nothing to ask the camera.
                    guard !call.isFinished else { return }
                    start { result in
                        call.finish(result)
                    }
                }
            }
        } onCancel: {
            call.finish(.failure(CancellationError()))
        }
    }

    func files() async throws -> [CameraFileEntry] {
        guard await authorize() else {
            // Leaving the screen while iOS asks is not a "no".
            try Task.checkCancellation()
            throw CameraTransportError.notAuthorized
        }
        guard !removed else { throw CameraTransportError.disconnected }
        let device = self.device
        if await MainActor.run(body: { !device.hasOpenSession }) {
            lock.withLock { isCatalogComplete = false }
            let _: Bool = try await request { done in
                device.requestOpenSession(options: nil) { error in
                    done(error.map { .failure($0) } ?? .success(true))
                }
            }
        }
        try await waitForCatalog()
        let (entries, byPath) = await MainActor.run { () -> ([CameraFileEntry], [String: (file: ICCameraFile, size: Int64)]) in
            var entries: [CameraFileEntry] = []
            var byPath: [String: (file: ICCameraFile, size: Int64)] = [:]
            for case let file as ICCameraFile in device.mediaFiles ?? [] {
                guard let path = Self.path(of: file), byPath[path] == nil else { continue }
                let size = Int64(file.fileSize)
                byPath[path] = (file, size)
                // The file's date on the card, as a card reader reads it: the
                // same photo read either way is the same "already imported".
                entries.append(CameraFileEntry(path: path, size: size,
                                               date: file.fileModificationDate ?? file.creationDate ?? file.exifCreationDate))
            }
            return (entries, byPath)
        }
        lock.withLock { files = byPath }
        return entries
    }

    /// The camera lists its files after the session opens; a 64 GB card can
    /// take a while. Done at 100 % or on the framework's word; a catalog
    /// that does not move for `catalogStall` is a camera not answering.
    private func waitForCatalog() async throws {
        let device = self.device
        var lastProgress = (-1, -1)
        var lastChange = ContinuousClock.now
        while true {
            try Task.checkCancellation()
            guard !removed else { throw CameraTransportError.disconnected }
            let (percent, count) = await MainActor.run { (Int(device.contentCatalogPercentCompleted), device.mediaFiles?.count ?? 0) }
            if percent >= 100 || lock.withLock({ isCatalogComplete }) { return }
            if (percent, count) != lastProgress {
                lastProgress = (percent, count)
                lastChange = .now
            } else if ContinuousClock.now - lastChange > Self.catalogStall {
                throw CameraTransportError.notResponding
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// `DCIM/100CANON/IMG_0042.CR3`: the folder names up to the root.
    @MainActor
    private static func path(of file: ICCameraFile) -> String? {
        guard let name = file.name ?? file.originalFilename, !name.isEmpty else { return nil }
        var components = [name]
        var folder = file.parentFolder
        while let current = folder {
            if let folderName = current.name, !folderName.isEmpty { components.insert(folderName, at: 0) }
            folder = current.parentFolder
        }
        return components.joined(separator: "/")
    }

    private func entry(_ path: String) throws -> (file: ICCameraFile, size: Int64) {
        try lock.withLock {
            if isRemoved { throw CameraTransportError.disconnected }
            guard let entry = files[path] else { throw CameraTransportError.unreadable }
            return entry
        }
    }

    func size(of path: String) async throws -> Int64 {
        try entry(path).size
    }

    func read(_ path: String, offset: Int64, length: Int) async throws -> Data {
        let file = try entry(path).file
        return try await request { [weak self] done in
            file.requestReadData(atOffset: off_t(offset), length: off_t(length)) { data, error in
                if let data, error == nil {
                    done(.success(data))
                } else {
                    done(.failure(self?.removed == false ? CameraTransportError.unreadable : CameraTransportError.disconnected))
                }
            }
        }
    }

    func thumbnail(_ path: String, maxPixel: Int) async -> Data? {
        guard let file = try? entry(path).file else { return nil }
        let data: Data? = try? await request { done in
            file.requestThumbnailData(options: [.imageSourceThumbnailMaxPixelSize: maxPixel]) { data, error in
                done(data.map { .success($0) } ?? .failure(error ?? CameraTransportError.unreadable))
            }
        }
        return data
    }

    func eject() async throws {
        // Already gone (unplugged, or its session closed asleep): nothing was
        // ejected, so it is not said to be.
        guard !removed else { throw CameraTransportError.disconnected }
        let device = self.device
        // The camera vanishing while it ejects is the eject working.
        let _: Bool = try await request(whenRemoved: .success(true)) { done in
            device.requestEject { error in done(error.map { .failure($0) } ?? .success(true)) }
        }
    }
}

extension ImageCaptureTransport: ICCameraDeviceDelegate {
    /// ShotDex never closes a session itself: a closed one is a camera that
    /// went to sleep or was switched off — gone, as far as a read goes.
    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) { markRemoved() }
    func didRemove(_ device: ICDevice) { markRemoved() }
    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        lock.withLock { isCatalogComplete = true }
    }
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}

/// A continuation resumed exactly once, whoever answers first: the
/// framework, a cancel, or the camera going. An answer that comes before the
/// continuation is installed is kept for it.
final class OnceCall<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var early: Result<T, Error>?
    private var finished = false
    /// Runs once, after the answer: the request's way out is dropped.
    var onFinish: (@Sendable () -> Void)? {
        get { lock.withLock { _onFinish } }
        set { lock.withLock { _onFinish = newValue } }
    }
    private var _onFinish: (@Sendable () -> Void)?

    var isFinished: Bool { lock.withLock { finished } }

    func install(_ continuation: CheckedContinuation<T, Error>) {
        let answer: Result<T, Error>? = lock.withLock {
            if let early { return early }
            self.continuation = continuation
            return nil
        }
        if let answer { continuation.resume(with: answer) }
    }

    func finish(_ result: Result<T, Error>) {
        let (waiting, after): (CheckedContinuation<T, Error>?, (@Sendable () -> Void)?) = lock.withLock {
            guard !finished else { return (nil, nil) }
            finished = true
            let after = _onFinish
            _onFinish = nil
            if let continuation {
                self.continuation = nil
                return (continuation, after)
            }
            early = result
            return (nil, after)
        }
        waiting?.resume(with: result)
        after?()
    }
}

/// The ways out of every request in flight, for the moment the camera goes.
final class PendingRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var ends: [UUID: @Sendable () -> Void] = [:]

    func add(_ end: @escaping @Sendable () -> Void) -> UUID {
        let token = UUID()
        lock.withLock { ends[token] = end }
        return token
    }

    func remove(_ token: UUID) {
        _ = lock.withLock { ends.removeValue(forKey: token) }
    }

    func endAll() {
        let all = lock.withLock { () -> [@Sendable () -> Void] in
            defer { ends = [:] }
            return Array(ends.values)
        }
        for end in all { end() }
    }
}

extension CameraCardReader {
    /// A tile's picture (FS-20 §9: the camera's own preview, never a RAW
    /// decode), sized for the grid.
    func thumbnailImage(_ path: String, maxPixel: Int) async -> CGImage? {
        guard let data = await thumbnail(path, maxPixel: maxPixel),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
