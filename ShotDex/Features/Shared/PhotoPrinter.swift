#if os(iOS)
import Photos
import UIKit

/// Print… from the viewer's ⋯ and a selection's ⋯, and File › Print… ⌘P in
/// the iPad menu bar (FS-21.01b §5, plan task 41): the system's print sheet
/// over the photos. Each photo is drawn once at print size into a scratch
/// JPEG off the main actor and handed over as a file, one at a time — a
/// selection of a hundred never sits in memory as a hundred decoded images.
/// Photos only: videos and photos with no copy in Photos are left out and
/// counted (Share has Print for those).
@MainActor
enum PhotoPrinter {
    /// The longest side a photo is printed at: 300 dpi over an 8-inch side.
    static let printEdge: CGFloat = 2400
    /// One print being prepared at a time.
    private static var isPreparing = false

    static func print(_ ids: [String], photoLibrary: PhotoLibraryService, banner: AppBannerModel) {
        guard !isPreparing else { return }
        guard UIPrintInteractionController.isPrintingAvailable else {
            banner.show(String(localized: "Printing isn’t available on this device.", comment: "Print… where the system offers no printing"),
                        readingTime: AddToCollectionSheet.toastReadingTime)
            return
        }
        let assets = PhotoLibraryService.fetchAssets(ids: ids).filter { $0.mediaType == .image }
        guard !assets.isEmpty else {
            banner.show(String(localized: "These photos can’t be printed from here. Share them and choose Print.",
                               comment: "Print… on a selection with no photo in Photos (videos, file photos)"),
                        readingTime: AddToCollectionSheet.toastReadingTime)
            return
        }
        isPreparing = true
        banner.show(assets.count > 1
                    ? String(localized: "Preparing \(assets.count) photos to print…", comment: "Print… on several photos, while they are read (plural)")
                    : String(localized: "Preparing to print…", comment: "Print… on one photo, while it is read (from iCloud if need be)"),
                    readingTime: AddToCollectionSheet.toastReadingTime)
        Task {
            defer { isPreparing = false }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("print-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var files: [URL] = []
            for (index, asset) in assets.enumerated() {
                guard let image = await image(of: asset) else { continue }
                let url = folder.appendingPathComponent("photo-\(index).jpg")
                let written = await Task.detached(priority: .userInitiated) { () -> Bool in
                    guard let data = image.jpegData(compressionQuality: 0.92) else { return false }
                    return (try? data.write(to: url)) != nil
                }.value
                if written { files.append(url) }
            }
            guard !files.isEmpty else {
                try? FileManager.default.removeItem(at: folder)
                banner.show(String(localized: "The photos couldn’t be read for printing. Try again when they have downloaded.",
                                   comment: "Print… when no photo could be read from Photos (offline iCloud originals)"),
                            readingTime: AddToCollectionSheet.toastReadingTime)
                return
            }
            let controller = UIPrintInteractionController.shared
            let info = UIPrintInfo.printInfo()
            info.outputType = .photo
            info.jobName = files.count == 1
                ? String(localized: "Photo", comment: "Print job name for one photo")
                : String(localized: "\(files.count) Photos", comment: "Print job name for several photos (plural)")
            controller.printInfo = info
            controller.printingItems = files
            let presented = controller.present(animated: true) { _, _, _ in
                try? FileManager.default.removeItem(at: folder)
            }
            if !presented { try? FileManager.default.removeItem(at: folder) }
            // Said once the sheet is up: fewer pages than photos chosen.
            let left = ids.count - files.count
            if presented, left > 0 {
                banner.show(left == 1
                            ? String(localized: "1 item can’t be printed from here and was left out.", comment: "Print…: one video, file photo or unreadable photo left out")
                            : String(localized: "\(left) items can’t be printed from here and were left out.", comment: "Print…: videos, file photos or unreadable photos left out (plural)"),
                            readingTime: AddToCollectionSheet.toastReadingTime)
            }
        }
    }

    /// The photo at print size, from iCloud if it has to come down.
    private static func image(of asset: PHAsset) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .exact
        let scale = printEdge / CGFloat(max(asset.pixelWidth, asset.pixelHeight, 1))
        let size = scale < 1
            ? CGSize(width: (CGFloat(asset.pixelWidth) * scale).rounded(), height: (CGFloat(asset.pixelHeight) * scale).rounded())
            : PHImageManagerMaximumSize
        return await withCheckedContinuation { continuation in
            // `.highQualityFormat` answers once.
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
#endif
