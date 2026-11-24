import Foundation

/// A camera (or a card the system shows as one) on the cable, as the system's
/// camera access gives it to an app (FS-20 §4: ImageCaptureCore). Everything
/// an import needs from it, so the rules above it run in a test with no
/// camera: list the files, read a range of bytes, a thumbnail, eject.
protocol CameraTransport: AnyObject, Sendable {
    var name: String { get }
    /// The system's id for the device: two cards both called `EOS_DIGITAL`
    /// are still two cameras.
    var deviceID: String { get }
    /// Still on the cable. Asked after a read fails, to tell "this file"
    /// from "the camera".
    func isConnected() async -> Bool
    /// Every file the camera holds, its folders from the card's root.
    func files() async throws -> [CameraFileEntry]
    /// The file's size as the camera lists it: a read goes until it has
    /// that many bytes, so a short answer can never pass for a whole file.
    func size(of path: String) async throws -> Int64
    /// Up to `length` bytes from `offset`.
    func read(_ path: String, offset: Int64, length: Int) async throws -> Data
    /// The camera's own preview of a file (an embedded JPEG), for a tile.
    func thumbnail(_ path: String, maxPixel: Int) async -> Data?
    /// The camera lets its card go (or the card reader its card).
    func eject() async throws
}

/// One file a camera lists: folder names from the root, not a path on disk.
struct CameraFileEntry: Sendable, Hashable {
    /// `DCIM/100CANON/IMG_0042.CR3`: the same shape as a card's `CardFile.path`.
    let path: String
    let size: Int64
    let date: Date?
}

/// A transport's own word for what went wrong: the camera, or one file.
enum CameraTransportError: Error, Equatable, Sendable {
    case disconnected
    case unreadable
    /// iOS: the user said no to "access the contents of a camera".
    case notAuthorized
    /// The camera lists nothing and does not move: asleep, locked, or in a
    /// USB mode that does not share its card.
    case notResponding
}

/// A camera read the way a card is (FS-20 §4–5): the same file list, the
/// same 1 MB chunks, the same two failures — so `CardCatalog`, the hash pass
/// and `IngestRunner` cannot tell a camera from a card reader.
struct CameraCardReader: CardReader {
    let transport: any CameraTransport

    var name: String { transport.name }

    func list() async throws -> [CardFile] {
        let entries: [CameraFileEntry]
        do {
            entries = try await transport.files()
        } catch {
            throw await failure(error)
        }
        // A camera can list one file under two handles (a card in both slots
        // mirrored): one path is one file.
        var seen: Set<String> = []
        return entries.compactMap { entry in
            guard seen.insert(entry.path).inserted else { return nil }
            return CardFile(path: entry.path, size: entry.size, modified: entry.date)
        }
    }

    func read(_ path: String, chunkSize: Int, _ body: (Data) throws -> Void) async throws {
        precondition(chunkSize > 0)
        let size: Int64
        do {
            size = try await transport.size(of: path)
        } catch {
            throw await failure(error)
        }
        var offset: Int64 = 0
        while offset < size {
            try Task.checkCancellation()
            let data: Data
            do {
                data = try await transport.read(path, offset: offset, length: Int(min(Int64(chunkSize), size - offset)))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw await failure(error)
            }
            // Nothing back before the end: the file is cut short on the card,
            // and a copy of less than all of it must never verify.
            guard !data.isEmpty, Int64(data.count) <= size - offset else { throw await failure(CameraTransportError.unreadable) }
            try body(data)
            offset += Int64(data.count)
        }
    }

    func thumbnail(_ path: String, maxPixel: Int) async -> Data? {
        await transport.thumbnail(path, maxPixel: maxPixel)
    }

    /// After Import › Eject (FS-20 §7.5, AC-18) — the caller asks only when
    /// `IngestSummary.canEject` says every copy is verified. False when the
    /// camera refused or is gone.
    func eject() async -> Bool {
        do {
            try await transport.eject()
            return true
        } catch {
            return false
        }
    }

    /// The card's two failures (`CardReader`): gone, or only this file.
    private func failure(_ error: Error) async -> Error {
        switch error {
        case CameraTransportError.disconnected: return IngestFailure.cardDisconnected
        case CameraTransportError.notAuthorized, CameraTransportError.notResponding: return error
        case is CancellationError: return error
        case CameraTransportError.unreadable:
            return await transport.isConnected() ? IngestFailure.unreadable : IngestFailure.cardDisconnected
        case is IngestFailure: return error
        default: return await transport.isConnected() ? IngestFailure.unreadable : IngestFailure.cardDisconnected
        }
    }
}

/// Where an import reads a card from (FS-20 §4): its folder — a card
/// reader or a camera in mass-storage mode, picked once — or a camera
/// through the system's camera access.
enum IngestCardSource: Sendable {
    case folder(URL)
    case camera(CameraCardReader)

    var root: URL? {
        if case .folder(let root) = self { root } else { nil }
    }

    /// The same reader: one folder, or one opened camera. A camera unplugged
    /// and plugged back in is a new transport, and a model that still holds
    /// the old one reads nothing.
    func isSameReader(as other: IngestCardSource) -> Bool {
        switch (self, other) {
        case let (.folder(a), .folder(b)): a.standardizedFileURL.path == b.standardizedFileURL.path
        case let (.camera(a), .camera(b)): a.transport === b.transport
        default: false
        }
    }
}

/// A camera device as the browser reports it, before it is opened.
struct CameraDeviceInfo: Sendable, Hashable, Identifiable {
    /// The system's id for the device, stable while it stays plugged in.
    let id: String
    let name: String
    /// A card in a reader that the system also shows as a camera (it has a
    /// `DCIM` folder), not a camera speaking PTP over USB.
    let isMassStorage: Bool
    /// Mac: where that card is mounted. iOS does not say.
    let volumePath: String?
    let canEject: Bool
    /// A locked or untrusted iPhone or iPad: nothing on it can be read.
    let isAccessRestricted: Bool
}

/// Which cameras get a row in Sources (FS-20 §4) and the ids those rows
/// carry. A USB camera only ever comes this way; a card that the system
/// also shows as a camera gets a row only when it is not already there as a
/// folder card (picked once, opened by its volume) — one card, one row, and
/// the folder way wins because it can be ejected from the Mac and keeps the
/// bookmark of AC-20.
enum CameraRoster {
    private static let prefix = "camera:"

    /// The card id of a camera's row: never a volume UUID or a path, so it
    /// cannot meet a folder card's id.
    static func cardID(_ deviceID: String) -> String { prefix + deviceID }

    static func deviceID(_ cardID: String) -> String? {
        cardID.hasPrefix(prefix) ? String(cardID.dropFirst(prefix.count)) : nil
    }

    static func isCamera(_ cardID: String) -> Bool { cardID.hasPrefix(prefix) }

    /// A folder card plugged in now: its name and its folder's path.
    struct FolderCard: Sendable, Hashable {
        let name: String
        let path: String
    }

    static func visible(_ devices: [CameraDeviceInfo], folderCards: [FolderCard]) -> [CameraDeviceInfo] {
        devices
            .filter { !$0.isAccessRestricted }
            .filter { device in
                guard device.isMassStorage else { return true }
                return !folderCards.contains { isSameCard(device, $0) }
            }
            .sorted { a, b in
                switch a.name.localizedStandardCompare(b.name) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: a.id < b.id
                }
            }
    }

    /// The Mac knows where the camera's card is mounted: a folder card inside
    /// that volume is the same card. iOS does not, so the volume's name
    /// decides — a folder card picked at the card's root carries it.
    static func isSameCard(_ device: CameraDeviceInfo, _ folder: FolderCard) -> Bool {
        if let volume = device.volumePath {
            let volumePath = (volume as NSString).standardizingPath
            let folderPath = (folder.path as NSString).standardizingPath
            return folderPath == volumePath || folderPath.hasPrefix(volumePath.hasSuffix("/") ? volumePath : volumePath + "/")
        }
        return device.name.caseInsensitiveCompare(folder.name) == .orderedSame
    }
}
