import CoreGraphics
import Foundation
import GRDB
import ImageIO
import ShotDexKit
#if canImport(UIKit)
import UIKit
#endif

/// The quarter turns each photo's edit carries, for the pictures the grid,
/// the list and the viewer draw, and the files a share or an export writes,
/// without rendering the edit (FS-18.01b §2 AC-20, FS-02.04 §9d): without it
/// a Rotate would change nothing on screen. Only photos whose edit is a
/// recipe here — a Photos-only photo's picture is Photos' own render,
/// already turned.
@MainActor
@Observable
final class PhotoTurns {
    private(set) var turns: [String: Int] = [:]
    /// Bumped on every change: the Mac grid redraws the tiles on screen.
    private(set) var generation = 0
    /// Told which photos to draw again (iOS posts `.photoPictureChanged`).
    @ObservationIgnored var onChange: ([String]) -> Void = { _ in }
    @ObservationIgnored private var hasLoaded = false
    /// Orders reads and writes: a turn made while a read runs wins over it.
    @ObservationIgnored private var clock = 0
    @ObservationIgnored private var changedAt: [String: Int] = [:]
    @ObservationIgnored private var lastReload = 0

    func turns(of id: String) -> Int { turns[id] ?? 0 }

    /// Times each photo's picture was replaced since launch (`pictureChanged`).
    private var pictures: [String: Int] = [:]

    /// Changes whenever the photo must be drawn again: turned, or its picture replaced.
    func drawKey(of id: String) -> String { "\(turns(of: id)).\(pictures[id] ?? 0)" }

    /// Photos holds another picture for `id` now: draw it again.
    func pictureChanged(_ id: String) {
        pictures[id, default: 0] += 1
        generation &+= 1
    }

    /// Every turned recipe, read once (edited photos are few).
    func loadIfNeeded(_ database: AppDatabase) {
        guard !hasLoaded else { return }
        hasLoaded = true
        Task { await reload(database) }
    }

    /// Reads every turned recipe again, off the main actor: at launch, and
    /// after a source was read — its sidecars may have brought turns in.
    func reload(_ database: AppDatabase) async {
        let start = tick()
        lastReload = start
        guard let read = await Task.detached(priority: .utility, operation: { try? Self.read(database) }).value,
              lastReload == start else { return }
        apply(read, among: Set(turns.keys).union(read.keys), readAt: start)
    }

    /// A recipe saved (Rotate, Revert, the editor): its turns from now on.
    func set(_ id: String, recipe: PhotoEditRecipe?) {
        changedAt[id] = tick()
        change([id: PhotoRotation.displayTurns(recipe)])
    }

    /// One photo's recipe saved elsewhere (the editor): read it again.
    func refresh(_ id: String, database: AppDatabase) {
        let start = tick()
        Task {
            guard let read = await Task.detached(priority: .utility, operation: { try? Self.read(database, only: id) }).value else { return }
            apply(read, among: [id], readAt: start)
        }
    }

    private func tick() -> Int {
        clock += 1
        return clock
    }

    private func apply(_ read: [String: Int], among ids: Set<String>, readAt start: Int) {
        change(ids.reduce(into: [:]) { if changedAt[$1, default: 0] <= start { $0[$1] = read[$1] ?? 0 } })
    }

    private func change(_ values: [String: Int]) {
        let changed = values.filter { turns(of: $0.key) != $0.value }
        guard !changed.isEmpty else { return }
        turns.merge(changed) { $1 }
        for (id, value) in changed where value == 0 { turns[id] = nil }
        generation &+= 1
        onChange(Array(changed.keys))
    }

    /// The turned photos, or the one asked for. Photos that are only in
    /// Photos are left out: their turn is Photos' business.
    nonisolated static func read(_ database: AppDatabase, only id: String? = nil) throws -> [String: Int] {
        try database.reader.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT r.photoId, r.recipe FROM photo_recipes r
                WHERE (? IS NULL OR r.photoId = ?)
                  AND (NOT EXISTS (SELECT 1 FROM photo_copies c WHERE c.photoId = r.photoId AND c.missingSince IS NULL)
                   OR EXISTS (SELECT 1 FROM photo_copies c WHERE c.photoId = r.photoId AND c.missingSince IS NULL AND c.kind != 'photos'))
                """, arguments: [id, id])
            var turns: [String: Int] = [:]
            for row in rows {
                let data: Data? = row["recipe"]
                guard let id: String = row["photoId"], let data,
                      let recipe = try? JSONDecoder().decode(PhotoEditRecipe.self, from: data) else { continue }
                let value = PhotoRotation.displayTurns(recipe)
                if value != 0 { turns[id] = value }
            }
            return turns
        }
    }
}

/// A picture turned by quarter turns, clockwise: what is drawn, and what is
/// written, for a photo whose recipe turns it.
enum QuarterTurn {
    nonisolated static func normalized(_ turns: Int) -> Int { ((turns % 4) + 4) % 4 }

    /// The picture's sides swap.
    nonisolated static func swapsSides(_ turns: Int) -> Bool { normalized(turns) % 2 == 1 }

    nonisolated static func size(_ size: CGSize, turns: Int) -> CGSize {
        swapsSides(turns) ? CGSize(width: size.height, height: size.width) : size
    }

    /// The EXIF orientation (1…8) that shows a picture stored with
    /// `orientation` turned further.
    nonisolated static func orientation(_ orientation: Int, turns: Int) -> Int {
        // Each cycle is one clockwise quarter turn per step; mirrored pictures have their own.
        for cycle in [[1, 6, 3, 8], [2, 7, 4, 5]] {
            if let index = cycle.firstIndex(of: orientation) { return cycle[(index + normalized(turns)) % 4] }
        }
        return Self.orientation(1, turns: turns)
    }

    /// Where a unit rect (origin top left) of the turned picture is in the picture before the turn.
    nonisolated static func unturned(_ rect: CGRect, turns: Int) -> CGRect {
        (0..<normalized(turns)).reduce(rect) { rect, _ in
            CGRect(x: rect.minY, y: 1 - rect.maxX, width: rect.height, height: rect.width)
        }
    }

    /// The pixels redrawn turned.
    nonisolated static func image(_ image: CGImage, turns: Int) -> CGImage {
        let turns = normalized(turns)
        guard turns != 0 else { return image }
        let width = image.width, height = image.height
        let (outWidth, outHeight) = turns == 2 ? (width, height) : (height, width)
        // The bitmap is RGB: a grey or CMYK picture's own space does not fit it.
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return image }
        context.interpolationQuality = .high
        // Core Graphics is y-up: a clockwise turn on screen is a negative angle.
        context.translateBy(x: CGFloat(outWidth) / 2, y: CGFloat(outHeight) / 2)
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        context.draw(image, in: CGRect(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2, width: CGFloat(width), height: CGFloat(height)))
        return context.makeImage() ?? image
    }

    #if canImport(UIKit)
    /// The same decoded pixels, shown turned: nothing is redrawn.
    nonisolated static func image(_ image: UIImage, turns: Int) -> UIImage {
        guard normalized(turns) != 0, let pixels = image.cgImage else { return image }
        let shown = orientation(Int(CGImagePropertyOrientation(image.imageOrientation).rawValue), turns: turns)
        return UIImage(cgImage: pixels, scale: image.scale,
                       orientation: UIImage.Orientation(CGImagePropertyOrientation(rawValue: UInt32(shown)) ?? .up))
    }
    #endif
}

#if canImport(UIKit)
extension CGImagePropertyOrientation {
    fileprivate init(_ orientation: UIImage.Orientation) {
        self = switch orientation {
        case .up: .up
        case .upMirrored: .upMirrored
        case .down: .down
        case .downMirrored: .downMirrored
        case .left: .left
        case .leftMirrored: .leftMirrored
        case .right: .right
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

extension UIImage.Orientation {
    fileprivate init(_ orientation: CGImagePropertyOrientation) {
        self = switch orientation {
        case .up: .up
        case .upMirrored: .upMirrored
        case .down: .down
        case .downMirrored: .downMirrored
        case .left: .left
        case .leftMirrored: .leftMirrored
        case .right: .right
        case .rightMirrored: .rightMirrored
        }
    }
}
#endif
