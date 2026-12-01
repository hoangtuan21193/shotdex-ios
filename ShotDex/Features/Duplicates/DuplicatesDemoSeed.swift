#if DEBUG && os(iOS)
import os
import Photos
import UIKit

/// `-ShotDexDemoDuplicates`: a few Similar groups on a simulator, where
/// Vision hands every photo the same feature print and Similar can never be
/// found for real (FS-06.06 §4a; measured 2026-11-10). Writes, once per
/// library, a handful of generated landscapes — gradients and hills, no
/// people — into Photos and hands their ids to `DuplicatesModel` as Similar
/// groups of 2, 2, 3, 5 and 7 — the last wider than the Duo inner's row. Their index rows may not exist yet, so the
/// members carry no file name or size: the card has to read them from the
/// asset (the Duo bug of 2026-12-01, "File —").
///
/// `-ShotDexDemoDuplicatesProgress` adds a check that never ends ("Step 3 of
/// 3 · 72 of 21,096"), so the progress can be photographed; Stop clears it.
enum DuplicatesDemoSeed {
    static let argument = "-ShotDexDemoDuplicates"
    private static let storeKey = "debug.demoDuplicateGroups.v2"

    /// Simulator only: on a phone it would write into a real library.
    static var isOn: Bool {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains(argument)
        #else
        false
        #endif
    }

    private struct Scene {
        var name: String
        var sky: (UIColor, UIColor)
        var hills: [UIColor]
    }

    private static let scenes: [(Scene, Int)] = [
        (Scene(name: "Coast", sky: (UIColor(red: 0.27, green: 0.44, blue: 0.56, alpha: 1), UIColor(red: 0.97, green: 0.85, blue: 0.69, alpha: 1)),
               hills: [UIColor(red: 0.34, green: 0.38, blue: 0.48, alpha: 1), UIColor(red: 0.20, green: 0.29, blue: 0.27, alpha: 1)]), 2),
        (Scene(name: "Dunes", sky: (UIColor(red: 0.55, green: 0.70, blue: 0.86, alpha: 1), UIColor(red: 0.98, green: 0.93, blue: 0.80, alpha: 1)),
               hills: [UIColor(red: 0.85, green: 0.62, blue: 0.38, alpha: 1), UIColor(red: 0.70, green: 0.45, blue: 0.26, alpha: 1)]), 2),
        (Scene(name: "Forest", sky: (UIColor(red: 0.18, green: 0.30, blue: 0.42, alpha: 1), UIColor(red: 0.80, green: 0.86, blue: 0.80, alpha: 1)),
               hills: [UIColor(red: 0.22, green: 0.40, blue: 0.28, alpha: 1), UIColor(red: 0.10, green: 0.22, blue: 0.15, alpha: 1)]), 3),
        (Scene(name: "Lake", sky: (UIColor(red: 0.40, green: 0.33, blue: 0.55, alpha: 1), UIColor(red: 0.95, green: 0.72, blue: 0.62, alpha: 1)),
               hills: [UIColor(red: 0.30, green: 0.30, blue: 0.42, alpha: 1), UIColor(red: 0.16, green: 0.20, blue: 0.30, alpha: 1)]), 5),
        (Scene(name: "Field", sky: (UIColor(red: 0.62, green: 0.78, blue: 0.90, alpha: 1), UIColor(red: 0.96, green: 0.96, blue: 0.88, alpha: 1)),
               hills: [UIColor(red: 0.58, green: 0.66, blue: 0.30, alpha: 1), UIColor(red: 0.40, green: 0.50, blue: 0.20, alpha: 1)]), 7),
    ]

    /// The groups' asset ids, writing the photos first when the library
    /// does not hold them (a fresh or erased simulator).
    static func groups() async -> [[String]] {
        guard isOn, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return [] }
        if let stored = UserDefaults.standard.array(forKey: storeKey) as? [[String]], !stored.isEmpty {
            let ids = stored.flatMap { $0 }
            if PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).count == ids.count { return stored }
        }
        var created: [[String]] = []
        for (scene, count) in scenes {
            var ids: [String] = []
            for variant in 0..<count {
                guard let data = render(scene, variant: variant) else { continue }
                if let id = await save(data, name: "DEMO_\(scene.name)_\(variant + 1).JPG", minutesAgo: variant) { ids.append(id) }
            }
            if ids.count > 1 { created.append(ids) }
        }
        UserDefaults.standard.set(created, forKey: storeKey)
        return created
    }

    /// One landscape, 1600×1200; each variant a little brighter and shifted,
    /// as a re-save or a second frame would be.
    private static func render(_ scene: Scene, variant: Int) -> Data? {
        let size = CGSize(width: 1600, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let shift = CGFloat(variant) * 18
            let colors = [scene.sky.0.cgColor, scene.sky.1.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.7), options: [.drawsAfterEndLocation])
            }
            UIColor(red: 1, green: 0.9, blue: 0.72, alpha: 0.9).setFill()
            cg.fillEllipse(in: CGRect(x: 1000 + shift, y: 380, width: 110, height: 110))
            for (layer, color) in scene.hills.enumerated() {
                let base = size.height * (0.58 + CGFloat(layer) * 0.14)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...8 {
                    let x = CGFloat(step) / 8 * size.width
                    let wave = CGFloat((step + layer) % 3) * 40 - 40
                    path.addLine(to: CGPoint(x: x - shift, y: base + wave))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.close()
                color.setFill()
                path.fill()
            }
            UIColor(white: 1, alpha: CGFloat(variant) * 0.04).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
        }
        return image.jpegData(compressionQuality: 0.9 - Double(variant) * 0.08)
    }

    private static func save(_ data: Data, name: String, minutesAgo: Int) async -> String? {
        let id = OSAllocatedUnfairLock<String?>(initialState: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = name
                request.addResource(with: .photo, data: data, options: options)
                request.creationDate = Date(timeIntervalSinceNow: -Double(minutesAgo) * 60 - 86_400)
                let created = request.placeholderForCreatedAsset?.localIdentifier
                id.withLock { $0 = created }
            }
        } catch {
            return nil
        }
        return id.withLock { $0 }
    }
}
#endif
