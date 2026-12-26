import CoreGraphics
import CoreImage
import Foundation
import GRDB
import PencilKit
@testable import ShotDexKit
import Testing
@testable import ShotDex

/// Rotate on a photo with text, shapes and drawings on it (FS-02.04 §9c,
/// AC-16…AC-18): every layer turns with the photo, and an edit that does not
/// read is never written over.
@Suite(.serialized)
struct PhotoRotationLayersTests {
    private static let landscape = CGSize(width: 600, height: 400)

    /// A caption long enough to wrap, a tilted arrow, a filled box and a
    /// scribble, none of them centred.
    private static func layers() -> [PhotoOverlay] {
        var caption = PhotoOverlay.text()
        caption.text = "A caption long enough to run onto a second line of the photo"
        caption.center = NormalizedPoint(x: 0.4, y: 0.8)
        caption.size = 0.08
        var arrow = PhotoOverlay.shape(.arrow)
        arrow.center = NormalizedPoint(x: 0.7, y: 0.3)
        arrow.rotationDegrees = 20
        arrow.strokeWidth = 0.03
        var box = PhotoOverlay.shape(.rectangle)
        box.center = NormalizedPoint(x: 0.2, y: 0.25)
        box.size = 0.2
        box.isFilled = true
        return [caption, arrow, box, .drawing(drawing())]
    }

    /// One thick stroke near the top left of a 300×200 canvas.
    private static func drawing() -> PhotoDrawing {
        let points = [CGPoint(x: 30, y: 130), CGPoint(x: 60, y: 170), CGPoint(x: 110, y: 180)].enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) / 10, size: CGSize(width: 12, height: 12), opacity: 1,
                          force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .red), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0)))
        return PhotoDrawing(data: PKDrawing(strokes: [stroke]).dataRepresentation(), canvasWidth: 300, canvasHeight: 200)
    }

    private static func recipe(_ overlays: [PhotoOverlay]) -> PhotoEditRecipe {
        var recipe = PhotoEditRecipe.identity
        recipe.overlays = overlays
        return recipe
    }

    /// A quadrant-coloured photo with `recipe`'s crop and layers on it, as the renderer lays them.
    private static func rendered(_ recipe: PhotoEditRecipe) throws -> [UInt8] {
        let whole = CGRect(origin: .zero, size: landscape)
        let photo = CIImage(color: CIColor(red: 0.1, green: 0.2, blue: 0.5)).cropped(to: whole)
        let corner = CIImage(color: CIColor(red: 0.1, green: 0.6, blue: 0.2)).cropped(to: CGRect(x: 0, y: 200, width: 300, height: 200))
        let cropped = PhotoRenderService.applyCrop(recipe.crop, to: corner.composited(over: photo))
        let origin = CGAffineTransform(translationX: -cropped.extent.minX, y: -cropped.extent.minY)
        let image = PhotoRenderService.applyOverlays(recipe.overlays, to: cropped.transformed(by: origin))
        return try pixels(image)
    }

    private static func pixels(_ image: CIImage) throws -> [UInt8] {
        let width = Int(image.extent.width), height = Int(image.extent.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        CIContext(options: [.useSoftwareRenderer: true]).render(
            image, toBitmap: &bytes, rowBytes: width * 4, bounds: image.extent, format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return bytes
    }

    /// Share of 4×4 blocks of two `width`-wide pictures that are clearly
    /// another colour. Blocks, not pixels: glyph edges are smoothed along
    /// another axis after a turn.
    private static func difference(_ a: [UInt8], _ b: [UInt8], width: Int) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        let height = a.count / 4 / width
        var off = 0
        for y in stride(from: 0, to: height, by: 4) {
            for x in stride(from: 0, to: width, by: 4) {
                let isOff = (0..<3).contains { channel in
                    var sum = 0
                    for dy in 0..<4 { for dx in 0..<4 {
                        let index = ((y + dy) * width + x + dx) * 4 + channel
                        sum += Int(a[index]) - Int(b[index])
                    } }
                    return abs(sum) > 16 * 60
                }
                if isOff { off += 1 }
            }
        }
        return Double(off) / Double(width * height / 16)
    }

    /// `pixels` of a `size` picture turned a quarter turn.
    private static func turned(_ pixels: [UInt8], size: CGSize, clockwise: Bool) -> [UInt8] {
        let width = Int(size.width), height = Int(size.height)
        var out = [UInt8](repeating: 0, count: pixels.count)
        for y in 0..<height {
            for x in 0..<width {
                let (newX, newY) = clockwise ? (height - 1 - y, x) : (y, width - 1 - x)
                for channel in 0..<4 { out[(newY * height + newX) * 4 + channel] = pixels[(y * width + x) * 4 + channel] }
            }
        }
        return out
    }

    /// AC-16: what Rotate shows is the picture as it was, turned — photo,
    /// caption (same line breaks), arrow, box and scribble together. Mirrored
    /// and cropped photos too, and each layer on its own.
    @Test(arguments: [PhotoRotationDirection.clockwise, .counterclockwise], [false, true])
    func theWholePictureTurns(_ direction: PhotoRotationDirection, isMirrored: Bool) throws {
        var stacks = Self.layers().map { [$0] }
        stacks.append(Self.layers())
        for overlays in stacks {
            var before = Self.recipe(overlays)
            before.crop.flippedHorizontally = isMirrored
            let expected = Self.turned(try Self.rendered(before), size: Self.landscape, clockwise: direction.isClockwise)
            let after = try Self.rendered(PhotoRotation.rotated(before, direction))
            #expect(Self.difference(expected, after, width: Int(Self.landscape.height)) < 0.005, "\(overlays.map(\.kind))")
        }
    }

    /// AC-16: four turns either way are the edit as it was, and turning back is an undo.
    @Test func fourTurnsKeepEveryLayer() throws {
        let start = Self.recipe(Self.layers())
        for direction in [PhotoRotationDirection.clockwise, .counterclockwise] {
            var turned = start
            for _ in 0..<4 { turned = PhotoRotation.rotated(turned, direction) }
            try Self.expectSame(turned, start)
            try Self.expectSame(PhotoRotation.rotated(PhotoRotation.rotated(start, direction), direction.inverse), start)
        }
    }

    private static func expectSame(_ a: PhotoEditRecipe, _ b: PhotoEditRecipe) throws {
        #expect(a.crop == b.crop)
        try #require(a.overlays.count == b.overlays.count)
        for (left, right) in zip(a.overlays, b.overlays) {
            #expect(abs(left.center.x - right.center.x) < 1e-9 && abs(left.center.y - right.center.y) < 1e-9)
            #expect(left.rotationDegrees == right.rotationDegrees)
            var plain = left
            plain.center = right.center
            plain.drawing = right.drawing
            #expect(plain == right)
            guard let mine = left.drawing, let theirs = right.drawing else { continue }
            #expect(mine.canvasWidth == theirs.canvasWidth && mine.canvasHeight == theirs.canvasHeight)
            let a = try PKDrawing(data: mine.data), b = try PKDrawing(data: theirs.data)
            #expect(a.strokes.count == b.strokes.count)
            #expect(abs(a.bounds.minX - b.bounds.minX) < 0.5 && abs(a.bounds.maxY - b.bounds.maxY) < 0.5)
        }
    }

    /// A layer already on its side, at 45° or upside down keeps its line
    /// breaks through a turn: the box runs along the same edge of the photo.
    @Test(arguments: [0.0, 20, 45, 90, 135, 180, -45, -90, -135, 200])
    func aCaptionKeepsItsBoxWidth(_ degrees: Double) {
        var caption = PhotoOverlay.text()
        caption.rotationDegrees = degrees
        let wide = CGRect(x: 0, y: 0, width: 600, height: 400), tall = CGRect(x: 0, y: 0, width: 400, height: 600)
        for direction in [PhotoRotationDirection.clockwise, .counterclockwise] {
            let turned = PhotoRotation.rotated(Self.recipe([caption]), direction).overlays[0]
            #expect(TextOverlayLayout.maximumWidth(for: caption, extent: wide) == TextOverlayLayout.maximumWidth(for: turned, extent: tall))
        }
    }

    /// The grid draws a mirrored photo unmirrored: its turns still stand it the right way up.
    @Test func aMirroredPhotoStandsTheRightWayUpInTheGrid() {
        var recipe = PhotoEditRecipe.identity
        recipe.crop.flippedHorizontally = true
        #expect(PhotoRotation.displayTurns(PhotoRotation.rotated(recipe, .clockwise)) == 1)
        #expect(PhotoRotation.displayTurns(PhotoRotation.rotated(recipe, .counterclockwise)) == 3)
    }

    /// AC-17: a row that does not decode is an edit, not "no edit": Rotate says so and leaves every byte.
    @Test func anUnreadableEditIsLeftAsItIs() throws {
        let database = try AppDatabase.makeEmpty(), store = PhotoRecipeStore(database: database)
        let unreadable = Data(#"{"adjustments":"from a later version"}"#.utf8)
        try database.writer.write { db in
            try db.execute(sql: "INSERT INTO photo_recipes (photoId, recipe, updatedAt) VALUES ('p', ?, 7)", arguments: [unreadable])
        }
        #expect(throws: PhotoRecipeStore.UnreadableRecipe.self) { try store.turn(photoId: "p", .clockwise) }
        let row = try #require(try database.reader.read { try Row.fetchOne($0, sql: "SELECT recipe, updatedAt FROM photo_recipes WHERE photoId = 'p'") })
        #expect(row["recipe"] == unreadable)
        #expect(row["updatedAt"] == 7)
        // A photo never edited still turns.
        #expect(try store.turn(photoId: "new", .clockwise).crop.quarterTurns == 1)
        #expect(try store.recipe(photoId: "new")?.crop.quarterTurns == 1)
    }

    /// AC-17: an edit that reads all but one layer is left as it is too: saving it turned would drop that layer.
    @Test func anEditWithOneUnreadableLayerIsLeftAsItIs() throws {
        let database = try AppDatabase.makeEmpty(), store = PhotoRecipeStore(database: database)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.recipe([.text(), .shape(.arrow)]))) as? [String: Any])
        var layers = try #require(json["overlays"] as? [[String: Any]])
        layers[1]["kind"] = "hologram"
        json["overlays"] = layers
        let stored = try JSONSerialization.data(withJSONObject: json)
        try database.writer.write { db in
            try db.execute(sql: "INSERT INTO photo_recipes (photoId, recipe, updatedAt) VALUES ('p', ?, 7)", arguments: [stored])
        }
        #expect(try store.recipe(photoId: "p")?.overlays.count == 1, "opening it still shows what reads")
        #expect(throws: PhotoRecipeStore.UnreadableRecipe.self) { try store.turn(photoId: "p", .clockwise) }
        #expect(try database.reader.read { try Data.fetchOne($0, sql: "SELECT recipe FROM photo_recipes") } == stored)
    }

    /// AC-18: the picture shows the fields filled in, the saved edit keeps them as typed.
    @Test func textFieldsAreFilledInOnlyForThePicture() {
        var caption = PhotoOverlay.text()
        caption.text = "Shot on {camera} · {lens}"
        let saved = PhotoRotation.rotated(Self.recipe([caption, .shape(.arrow)]), .clockwise)
        let drawn = saved.expandingTokens(OverlayTokenValues(camera: "Canon EOS R6"))
        #expect(saved.overlays[0].text == "Shot on {camera} · {lens}")
        #expect(drawn.overlays[0].text == "Shot on Canon EOS R6")
        #expect(drawn.overlays[1] == saved.overlays[1])
        #expect(drawn.crop == saved.crop)
    }

    /// One line says why photos were left, and none of them sends the user to the editor.
    @Test func theReasonThatNeedsTheUserComesFirst() {
        #expect(PhotoRotation.Skipped().message == nil)
        #expect(PhotoRotation.Skipped(unreadable: 1, editedElsewhere: 1, failed: 1, videos: 1).message?.contains("Revert to Original") == true)
        #expect(PhotoRotation.Skipped(editedElsewhere: 2, failed: 1).message?.contains("another app") == true)
        #expect(PhotoRotation.Skipped(failed: 3, videos: 1).message == "3 photos couldn’t be rotated. Try again.")
        #expect(PhotoRotation.Skipped(videos: 1).message?.hasPrefix("1 video") == true)
    }
}
