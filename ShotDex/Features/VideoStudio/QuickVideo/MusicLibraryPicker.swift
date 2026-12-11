import AVFoundation
import MediaPlayer
import SwiftUI

/// From Music… (FS-12.19 §6, D4): the system song picker over the Music
/// library, songs on this device only. Hands back the one item picked, or
/// nil when the user cancels.
struct MusicLibraryPicker: UIViewControllerRepresentable {
    let onPick: (MPMediaItem?) -> Void

    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let picker = MPMediaPickerController(mediaTypes: .music)
        picker.allowsPickingMultipleItems = false
        // Shown, so picking one gets the §6 message rather than a song
        // that is silently missing from the list.
        picker.showsCloudItems = true
        picker.showsItemsWithProtectedAssets = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: MPMediaPickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let onPick: (MPMediaItem?) -> Void

        init(onPick: @escaping (MPMediaItem?) -> Void) { self.onPick = onPick }

        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPickMediaItems collection: MPMediaItemCollection) {
            onPick(collection.items.first)
        }

        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) {
            onPick(nil)
        }
    }
}

enum MusicLibraryImport {
    enum Failure: Error {
        /// Protected (DRM) or streamed from Apple Music: no file to read.
        case protectedOrStreamed
        case unreadable
    }

    /// Whether the Music library may be read, asking the first time.
    static func requestAccess() async -> Bool {
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        @unknown default: return false
        }
    }

    static var isDenied: Bool {
        let status = MPMediaLibrary.authorizationStatus()
        return status == .denied || status == .restricted
    }

    /// Copies a picked song into My Music as an .m4a, like a Files import.
    @MainActor
    static func copy(_ item: MPMediaItem, into store: ImportedMusicStore) async throws -> ImportedMusicTrack {
        guard !item.hasProtectedAsset, !item.isCloudItem, let source = item.assetURL else {
            throw Failure.protectedOrStreamed
        }
        let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (title?.isEmpty == false ? title : nil) ?? String(localized: "Imported")
        // The title is the display name, not the file name: a long one
        // would pass the file system's limit.
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("song")
            .appendingPathExtension("m4a")
        try FileManager.default.createDirectory(at: temporary.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary.deletingLastPathComponent()) }
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetAppleM4A) else {
            throw Failure.unreadable
        }
        if #available(iOS 18, *) {
            do {
                try await session.export(to: temporary, as: .m4a)
            } catch {
                throw Failure.unreadable
            }
        } else {
            try await legacyExport(session, to: temporary)
        }
        return try store.add(from: temporary, displayName: name)
    }

    @available(iOS, deprecated: 18, message: "iOS 17 only; 18 uses export(to:as:)")
    private static func legacyExport(_ session: AVAssetExportSession, to url: URL) async throws {
        session.outputURL = url
        session.outputFileType = .m4a
        await session.export()
        guard session.status == .completed else { throw Failure.unreadable }
    }
}
