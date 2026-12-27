import Foundation

/// What the retired video tools kept on disk beside their `creations` rows:
///
/// - `Application Support/ImportedMusic` — the app's own copies of songs
///   added as background music, plus `names.json`. The originals stay where
///   the person added them from.
/// - `Caches/AudioAnalysis` — the beats and voices found in those songs and
///   in clips.
///
/// Both folders were written only by the video tools. Picked stickers and
/// logos (`Watermarks`) and imported LUTs are shared with other tools, so they
/// are not touched; nothing in Photos is either.
enum RetiredVideoFiles {
    /// Run at launch; costs two folder lookups once they are gone.
    static func remove(
        support: URL = .applicationSupportDirectory,
        caches: URL = .cachesDirectory,
        fileManager: FileManager = .default
    ) {
        for folder in [
            support.appendingPathComponent("ImportedMusic", isDirectory: true),
            caches.appendingPathComponent("AudioAnalysis", isDirectory: true),
        ] where fileManager.fileExists(atPath: folder.path) {
            try? fileManager.removeItem(at: folder)
        }
    }
}
