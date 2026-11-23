import Foundation

/// What a drop from Finder onto the Library window holds, and what ShotDex
/// asks about it (FS-18.01b §5, AC-28). Folders, drives and cards become
/// sources as before (FS-18.01 §7). Loose photo files are a question:
/// **Add Folder** makes the folder they sit in a source, **Copy to Photos
/// Library** copies just those files into Photos and adds no source.
///
/// A folder that is already a source, or sits inside one, is not offered
/// again: its photos are in the library already.
struct LooseFileDrop: Equatable, Sendable {
    struct Dropped: Equatable, Sendable {
        var url: URL
        var isFolder: Bool
    }

    /// Dropped folders, drives or cards: added as sources straight away.
    var folders: [URL] = []
    /// Dropped photo and video files: the question is about these.
    var photos: [URL] = []
    /// Anything else (a PDF, a Photos library package): refused with a reason.
    var unsupported: [URL] = []
    /// The folders the photos sit in that are not sources yet, each once,
    /// in drop order — what Add Folder adds.
    var foldersToAdd: [URL] = []
    /// The photos' folders that are a source already, or inside one.
    var foldersAlreadySources: [URL] = []

    /// A question to ask: there are loose photos.
    var asks: Bool { !photos.isEmpty }
    /// Add Folder has something to add; otherwise only Copy is offered.
    var offersAddFolder: Bool { !foldersToAdd.isEmpty }

    static func plan(_ dropped: [Dropped], sources: [SourceOverlap.Existing], mediaExtensions: Set<String>) -> LooseFileDrop {
        var plan = LooseFileDrop()
        var seenParents = Set<String>()
        for item in dropped {
            if item.isFolder {
                plan.folders.append(item.url)
                continue
            }
            guard mediaExtensions.contains(item.url.pathExtension.lowercased()) else {
                plan.unsupported.append(item.url)
                continue
            }
            plan.photos.append(item.url)
            let parent = item.url.deletingLastPathComponent().standardizedFileURL
            guard seenParents.insert(parent.path).inserted else { continue }
            // The same folder dropped alongside its own files is added once, as a folder.
            if dropped.contains(where: { $0.isFolder && $0.url.standardizedFileURL.path == parent.path }) { continue }
            if case .inside = SourceOverlap.check(parent.path, against: sources) {
                plan.foldersAlreadySources.append(parent)
            } else {
                plan.foldersToAdd.append(parent)
            }
        }
        return plan
    }

    /// The dialog's title: "Add “Downloads” as a Source?", "Add 2 Folders as
    /// Sources?", or — every folder already a source — "Copy 3 Photos to
    /// Photos Library?".
    var title: String {
        if foldersToAdd.count == 1, let folder = foldersToAdd.first {
            return String(localized: "Add “\(folder.lastPathComponent)” as a Source?",
                          comment: "Mac: photo files dropped on the window; their folder is the one named")
        }
        if foldersToAdd.count > 1 {
            return String(localized: "Add \(foldersToAdd.count) Folders as Sources?",
                          comment: "Mac: photo files from several folders dropped on the window")
        }
        return String(AttributedString(localized: "Copy ^[\(photos.count) Photo](inflect: true) to Photos Library?",
                                       comment: "Mac: photo files dropped from a folder that is already a source").characters)
    }

    /// The dialog's text: what each button does, in the user's terms — and
    /// what else the drop held (folders already added, files skipped).
    var message: String {
        var lines = [buttonsText]
        if !folders.isEmpty {
            lines.append(String(AttributedString(localized: "The ^[\(folders.count) folder](inflect: true) you dropped with them are being added as sources.",
                                                 comment: "Mac drop dialog: folders in the same drop were added straight away").characters))
        }
        if !unsupported.isEmpty {
            lines.append(String(AttributedString(localized: "^[\(unsupported.count) other file](inflect: true) skipped — not a photo or video.",
                                                 comment: "Mac drop dialog: files in the drop that are not photos or videos").characters))
        }
        return lines.joined(separator: "\n\n")
    }

    private var buttonsText: String {
        let count = photos.count
        if offersAddFolder {
            let place = foldersToAdd.count == 1
                ? String(localized: "“\(foldersToAdd[0].lastPathComponent)”", comment: "Mac drop dialog: one folder, quoted")
                : String(localized: "these folders", comment: "Mac drop dialog: several folders")
            return String(AttributedString(localized: "Add Folder shows every photo in \(place) and keeps it up to date, without moving any files. Copy to Photos Library copies just the ^[\(count) photo](inflect: true) you dropped into Photos.",
                                           comment: "Mac drop dialog: what Add Folder and Copy to Photos Library do").characters)
        }
        let folder = foldersAlreadySources.first?.lastPathComponent ?? ""
        return String(localized: "“\(folder)” is already a source, so these photos are in ShotDex. Copy to Photos Library also puts them in Photos.",
                      comment: "Mac drop dialog: the files' folder is already a source")
    }

    /// Video files go into Photos as videos.
    static func isVideo(_ url: URL) -> Bool {
        CardCatalog.movieExtensions.contains(url.pathExtension.lowercased())
    }

    /// Every extension a drop takes as a photo or video: what ImageIO reads,
    /// plus the movie types a card holds.
    static var mediaExtensions: Set<String> {
        ServerFolderListing.imageExtensions.union(CardCatalog.movieExtensions)
    }
}
