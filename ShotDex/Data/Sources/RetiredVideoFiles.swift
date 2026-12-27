import Foundation

/// What the retired video tools left in the caches: `Caches/AudioAnalysis`,
/// the beats and voices found in songs and clips. Nothing reads it.
///
/// The songs a person added (`Application Support/ImportedMusic`) are theirs
/// and may be the only copy left, so they stay until the user says otherwise.
/// Nothing in Photos is touched either.
enum RetiredVideoFiles {
    /// Run at launch; costs one folder lookup once it is gone.
    static func remove(caches: URL = .cachesDirectory, fileManager: FileManager = .default) {
        let folder = caches.appendingPathComponent("AudioAnalysis", isDirectory: true)
        guard fileManager.fileExists(atPath: folder.path) else { return }
        try? fileManager.removeItem(at: folder)
    }
}
