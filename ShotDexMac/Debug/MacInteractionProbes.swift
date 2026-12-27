#if DEBUG
import AppKit
import CryptoKit
import ShotDexKit

/// Demo-library proofs for loop rows 24h2/24h3 (FS-18 AC-20, AC-27), logged
/// in category `agent`. They never touch Photos: the demo's photos are
/// recipes in its own database, and its pictures are files in the temporary
/// folder.
@MainActor
enum MacInteractionProbes {
    /// `-ShotDexSection rotateRun` / `rotateViewer`: two photos (one in the
    /// viewer) turned with Rotate Counterclockwise, Edit › Undo, Redo —
    /// each step logged with the recipes' turns and the Edit menu's titles.
    /// Ends turned, for the screenshot.
    static func rotate(ids: [String], dependencies: MacDependencies, menu: MacPhotoMenu, undoManager: UndoManager?,
                       direction: PhotoRotationDirection) async {
        let store = PhotoRecipeStore(database: dependencies.database)
        // The second photo as a file photo (no Photos copy, demo database only): the recipe route;
        // the first stays a Photos photo: the PhotoKit route, through the demo's Photos editor.
        if ids.count > 1 {
            try? await dependencies.database.writer.write { db in
                try db.execute(sql: "DELETE FROM photo_copies WHERE photoId = ?", arguments: [ids[1]])
            }
        }
        func log(_ step: String) {
            let turns = ids.map { id in
                let recipe = ((try? store.recipe(photoId: id)) ?? nil) ?? MacDemoPhotosEditor.committed[id]
                return String(recipe?.crop.quarterTurns ?? 0)
            }.joined(separator: ",")
            let shown: String = ids.map { String(dependencies.rotations.turns(of: $0)) }.joined(separator: ",")
            let undo = undoManager?.undoMenuItemTitle ?? "", redo = undoManager?.redoMenuItemTitle ?? ""
            MacAgentProbe.log.notice("rotate run: \(step, privacy: .public) quarterTurns [\(turns, privacy: .public)] shown [\(shown, privacy: .public)] edit menu “\(undo, privacy: .public)” / “\(redo, privacy: .public)”")
        }
        log("before")
        menu.rotator.rotate(ids, direction, undoManager: undoManager)
        await menu.rotator.settle()
        try? await Task.sleep(for: .seconds(1))
        log("rotated")
        undoManager?.undo()
        await menu.rotator.settle()
        try? await Task.sleep(for: .seconds(1))
        log("undone")
        undoManager?.redo()
        await menu.rotator.settle()
        try? await Task.sleep(for: .seconds(1))
        log("redone")
    }

    /// `-ShotDexSection finderDragRun`: the scripted promise test. Gives the
    /// first demo photo an Exposure +0.65 recipe, then writes what a drop in
    /// Finder would get into `tmp/ShotDexFinderDrag`: that photo (render),
    /// again with ⌥ (original), the second photo (unedited) twice (the
    /// second numbered). Logs names, SHA-256 against the source, brightness,
    /// the promise's pasteboard types and the count of `.xmp` files. With
    /// `-ShotDexUnreadableEdits` the edited photo's drop fails and says why.
    static func finderDrag(rows: [LibraryGridItem], dependencies: MacDependencies, menu: MacPhotoMenu) async {
        guard rows.count >= 2 else { return }
        let edited = rows[0], plain = rows[1]
        var recipe = PhotoEditRecipe.identity
        recipe.adjustments.exposure = 0.65
        try? PhotoRecipeStore(database: dependencies.database).save(recipe, photoId: edited.assetId)
        MacDemoLibrary.spoilEditsIfAsked(dependencies.database)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexFinderDrag", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let drag = menu.finderDrag
        // The pasteboard item: a file promise that also carries the photo's id.
        if let promise = drag.writer(for: edited) as? MacPhotoPromise {
            let types = promise.writableTypes(for: .general).map(\.rawValue)
            let id = (promise.pasteboardPropertyList(forType: .shotDexPhoto) as? Data).map { String(decoding: $0, as: UTF8.self) } ?? ""
            MacAgentProbe.log.notice("finder drag promise types \(types.joined(separator: ","), privacy: .public) id \(id, privacy: .public)")
        }
        drag.prepare([edited.assetId, plain.assetId])
        try? await Task.sleep(for: .milliseconds(500))
        let source = { (id: String) in MacDemoLibrary.pictureFiles(for: [id]).first }
        let cases: [(LibraryGridItem, Bool, String)] = [(edited, false, "edited"), (edited, true, "edited ⌥"), (plain, false, "plain"), (plain, false, "plain again")]
        for (row, option, label) in cases {
            guard let promise = drag.writer(for: row) as? MacPhotoPromise else { continue }
            let plan = drag.plan(for: promise, optionHeld: option)
            do {
                let url = try await drag.write(row.assetId, originalFilename: promise.originalFilename, plan: plan, optionHeld: option, to: folder.appendingPathComponent(plan.fileName))
                let same = source(row.assetId).map { sha($0) == sha(url) } ?? false
                MacAgentProbe.log.notice("finder drag \(label, privacy: .public): \(String(describing: plan.output), privacy: .public) → \(url.lastPathComponent, privacy: .public) sameBytesAsOriginal \(same) brightness \(brightness(url)) original \(source(row.assetId).map(brightness) ?? -1)")
            } catch {
                MacAgentProbe.log.notice("finder drag \(label, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                // Said in the window as a real drop's failure is.
                drag.reportFailure(row.originalFilename ?? "", error)
            }
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        MacAgentProbe.log.notice("finder drag folder \(folder.path, privacy: .public): \(names.sorted().joined(separator: ", "), privacy: .public); xmp \(names.filter { $0.lowercased().hasSuffix(".xmp") }.count)")
    }

    private static func sha(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Mean luminance 0…255 of a 64-px thumbnail: an Exposure +0.65 render is brighter.
    private static func brightness(_ url: URL) -> Int {
        guard let image = MacViewerPhoto.read(url, maxPixel: 64),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = { context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)); return context.data }()
        else { return -1 }
        let pixels = data.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        var sum = 0
        for index in 0..<(image.width * image.height) {
            sum += (Int(pixels[index * 4]) * 299 + Int(pixels[index * 4 + 1]) * 587 + Int(pixels[index * 4 + 2]) * 114) / 1000
        }
        return sum / max(1, image.width * image.height)
    }
}
#endif
