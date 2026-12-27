import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import PencilKit
import Photos
import ShotDexKit
import SwiftUI
import Testing
import UIKit
@testable import ShotDex

/// FS-05 — Markup's own model, on photos in a folder (no photo library).
@MainActor
@Suite(.serialized) struct MarkupModelTests {
    // MARK: Fixtures

    static let metadata: PhotoMetadata = {
        var row = PhotoMetadata(assetId: "p", mediaType: 1, isFavorite: false, indexedAt: 0, exifStatus: "ok")
        row.normalizedCameraModel = "X-T5"
        row.focalLength = 56
        row.aperture = 1.4
        row.iso = 400
        return row
    }()

    /// A folder photo open in Markup, its saved edit `recipe`.
    @MainActor private struct Bench {
        let folder: URL
        let original: URL
        let model: MarkupModel
        let service: PhotoEditingService

        func clean() {
            model.close()
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func bench(_ recipe: PhotoEditRecipe? = nil, isWhole: Bool = true, width: Int = 600, height: Int = 400) async throws -> Bench {
        let folder = try PhotoTurnsTests.folder()
        let original = folder.appendingPathComponent("DSCF4127.jpg")
        try ServerEditHandoffTests.jpeg(width: width, height: height, gps: true).write(to: original)
        let service = PhotoEditingService(temporaryRoot: folder)
        service.savedFileRecipe = { _ in recipe }
        service.readsWholeFileRecipe = { _ in isWhole }
        let model = MarkupModel(origin: .fileCopy(FileCopyPhoto(photoId: "p", url: original)), service: service, metadata: Self.metadata)
        await model.load()
        return Bench(folder: folder, original: original, model: model, service: service)
    }

    /// A model that opened nothing: layers and Undo only.
    private func model() -> MarkupModel {
        MarkupModel(origin: .asset(PHAsset()), service: PhotoEditingService(), metadata: Self.metadata)
    }

    static func strokes(_ count: Int) -> Data {
        let strokes = (0..<count).map { index in
            let points = [CGFloat(10), 200].map {
                PKStrokePoint(location: CGPoint(x: $0, y: CGFloat(20 + index * 20)), timeOffset: 0, size: CGSize(width: 4, height: 4),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .red), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0)))
        }
        return PKDrawing(strokes: strokes).dataRepresentation()
    }

    private static let canvas = CGSize(width: 300, height: 200)

    private static func pixels(_ url: URL) throws -> (width: Int, height: Int) {
        try #require(PhotoEditOrigin.orientedPixelSize(of: url))
    }

    // MARK: Layers

    /// AC-26, AC-70, AC-76: opens with nothing to save and nothing to ask about.
    @Test func opensWithNothingChanged() async throws {
        let bench = try await bench()
        defer { bench.clean() }
        #expect(bench.model.loadFailure == nil && !bench.model.isLoading)
        #expect(bench.model.recipe.overlays.isEmpty)
        #expect(!bench.model.hasChanges && !bench.model.canUndo)
        #expect(bench.model.preview != nil)
        #expect(bench.model.aspect == 1.5)
        #expect(bench.model.shortEdgePixels == 400)
    }

    /// AC-93: a photo still opening (an iCloud download can take a minute)
    /// takes no layers: the edit read after them would replace them, and a
    /// save would then have written the photo without its earlier edit.
    @Test func aPhotoStillOpeningTakesNoLayers() async throws {
        var earlier = PhotoEditRecipe.identity
        earlier.crop.quarterTurns = 1
        let bench = try await bench(earlier)
        defer { bench.clean() }
        let model = MarkupModel(origin: bench.model.origin, service: bench.service, metadata: Self.metadata)
        let opening = Task { await model.load() }
        while !model.isLoading { await Task.yield() }
        model.addText()
        model.addDrawing()
        model.addShape(.oval)
        model.apply(SignaturePreset(name: "Me", createdAt: Date(), layers: [.shape(.line)]))
        #expect(model.recipe.overlays.isEmpty && !model.isEditingText)
        await opening.value
        #expect(!model.hasChanges && !model.canUndo && model.recipe.crop == earlier.crop)
        model.addShape(.oval)
        #expect(model.recipe.overlays.count == 1)
        model.close()
    }

    /// AC-40: each kind adds one layer, selected, and Undo takes that one away.
    @Test func eachKindAddsOneSelectedLayer() {
        let model = model()
        let pen = { model.addDrawing(); model.setStrokes(Self.strokes(1), canvasSize: Self.canvas, in: model.selectedLayerID!) }
        let adds: [(PhotoOverlayKind, () -> Void)] = [
            (.text, { model.addText(); model.commitText("Hello") }),
            (.image, { model.addImage(id: UUID(), assetIdentifier: nil) }),
            (.image, { model.apply(SignaturePreset(name: "Me", createdAt: Date(), layers: [.image(id: UUID(), assetIdentifier: nil)])) }),
            (.drawing, pen), (.drawing, pen),
            (.magnifier, { model.addMagnifier() }),
        ] + OverlayShapeStyle.allCases.map { style in (.shape, { model.addShape(style) }) }
        #expect(adds.count == 11)
        for (kind, add) in adds {
            let before = model.recipe.overlays
            add()
            #expect(model.recipe.overlays.count == before.count + 1)
            #expect(model.selectedLayer?.kind == kind)
            #expect(model.selectedLayerID == model.recipe.overlays.last?.id)
            #expect(model.hasChanges)
            model.undo()
            // Undoing the first stroke keeps the pen in hand on an empty layer; the next goes back.
            if kind == .drawing {
                #expect(model.isDrawing && model.recipe.overlays.last?.drawing == nil)
                model.undo()
            }
            #expect(model.recipe.overlays == before)
            model.redo()
            #expect(model.recipe.overlays.count == before.count + 1)
        }
    }

    /// AC-54: Cancel on a new text layer leaves no layer and no Undo step —
    /// and does not cost the Redo that was there.
    @Test func cancellingNewTextLeavesNothing() {
        let model = model()
        model.addShape(.oval)
        let oval = model.selectedLayerID
        model.addShape(.line)
        model.undo()
        model.select(oval)
        for end in [{ model.cancelTextEntry() }, { model.commitText("  ") }, { model.undo() }] {
            model.addText()
            #expect(model.isEditingText && model.selectedLayer?.kind == .text)
            end()
            #expect(!model.isEditingText)
            #expect(model.recipe.overlays.map(\.id) == [oval])
            #expect(model.selectedLayerID == oval)
            #expect(model.canRedo)
        }
        model.undo()
        #expect(!model.canUndo && !model.hasChanges)
    }

    /// Typing straight into the inspector (iPad, Mac) on a new layer is one
    /// step with the layer; on an old one, one step of its own.
    @Test func typingInTheInspectorIsOneStep() {
        let model = model()
        for text in ["first", "second"] {
            if text == "first" { model.addText() }
            model.beginGesture(.value)
            for end in text.indices { model.updateSelectedLayer { $0.text = String(text[...end]) } }
            model.endGesture(.value)
        }
        #expect(model.selectedLayer?.text == "second")
        model.undo()
        #expect(model.recipe.overlays.map(\.text) == ["first"])
        model.undo()
        #expect(model.recipe.overlays.isEmpty && !model.canUndo)
    }

    /// AC-28, AC-30: Pen twice is two layers; each stroke is one Undo step.
    @Test func strokesGoIntoTheirOwnLayer() throws {
        let model = model()
        model.addDrawing()
        let first = try #require(model.selectedLayerID)
        for count in 1...3 { model.setStrokes(Self.strokes(count), canvasSize: Self.canvas, in: first) }
        model.undo()
        let drawn = try #require(model.selectedLayer?.drawing?.data)
        #expect(model.selectedLayerID == first)
        #expect(try PKDrawing(data: drawn).strokes.count == 2)
        // The canvas reports the strokes the Undo gave it: not a new step.
        model.setStrokes(drawn, canvasSize: Self.canvas, in: first)
        #expect(model.canRedo)

        model.addDrawing()
        model.setStrokes(Self.strokes(1), canvasSize: Self.canvas, in: try #require(model.selectedLayerID))
        #expect(model.recipe.overlays.map(\.kind) == [.drawing, .drawing])
        // Late strokes from the canvas of the first layer stay in it.
        model.setStrokes(Self.strokes(3), canvasSize: Self.canvas, in: first)
        let drawings = model.recipe.overlays.compactMap(\.drawing)
        #expect(try drawings.map { try PKDrawing(data: $0.data).strokes.count } == [3, 1])

        // A pen never used is no layer once another is picked.
        model.addDrawing()
        model.select(first)
        #expect(model.recipe.overlays.count == 2)
    }

    /// AC-43, AC-45: reorder and Remove All are one step each.
    @Test func reorderAndRemoveAllUndo() {
        let model = model()
        for style in [OverlayShapeStyle.rectangle, .oval, .line] { model.addShape(style) }
        let back = model.recipe.overlays.map(\.id)
        #expect(!model.canMove(back[2], forward: true) && model.canMove(back[0], forward: true))
        model.moveLayers(fromDisplay: IndexSet(integer: 2), toDisplay: 0)
        #expect(model.recipe.overlays.map(\.id) == [back[1], back[2], back[0]])
        model.undo()
        #expect(model.recipe.overlays.map(\.id) == back)
        model.move(back[0], forward: true)
        #expect(model.recipe.overlays.map(\.id) == [back[1], back[0], back[2]])
        model.undo()
        model.deleteAll()
        #expect(model.recipe.overlays.isEmpty && model.selectedLayerID == nil)
        model.undo()
        #expect(model.recipe.overlays.map(\.id) == back)
    }

    @Test func duplicateRenameHideAndDelete() throws {
        let model = model()
        model.addShape(.arrow)
        let arrow = try #require(model.selectedLayer)
        #expect(!arrow.shapeStyle.supportsFill)
        model.duplicate(arrow.id)
        #expect(model.recipe.overlays.count == 2 && model.selectedLayerID != arrow.id)
        model.rename(arrow.id, to: "  Pointer ")
        #expect(model.displayName(of: model.recipe.overlays[0]) == "Pointer")
        model.rename(arrow.id, to: "")
        #expect(model.displayName(of: model.recipe.overlays[0]) == "Arrow 1")
        model.toggleVisibility(arrow.id)
        #expect(!model.recipe.overlays[0].isVisible)
        model.delete(arrow.id)
        #expect(model.recipe.overlays.map(\.id) == [model.selectedLayerID])
        // Another change of nothing is no step.
        let steps = model.canUndo
        model.delete(arrow.id)
        #expect(model.canUndo == steps)
    }

    /// New layers take the colour and font last used.
    @Test func newLayersInheritTheLook() {
        let model = model()
        model.addText()
        model.commitText("A")
        model.updateSelectedLayer {
            $0.fill = .black
            $0.fontPostScriptName = "Georgia-Bold"
            $0.fontFamilyName = "Georgia"
        }
        model.addText()
        #expect(model.selectedLayer?.fontPostScriptName == "Georgia-Bold")
        model.addShape(.rectangle)
        #expect(model.selectedLayer?.fill == .black)
    }

    // MARK: Gestures

    /// AC-60…AC-65: a drag, or a pinch with a twist, is one step, keeps the
    /// centre when it resizes, and asks for no picture.
    @Test func aGestureIsOneStepAndRendersNothing() async throws {
        let bench = try await bench()
        defer { bench.clean() }
        let model = bench.model
        model.addText()
        model.commitText("Hi")
        model.updateSelectedLayer { $0.rotationDegrees = 30 }
        await model.settlePreview()
        let start = try #require(model.selectedLayer), renders = model.renderCount

        model.beginGesture(.move)
        for step in 1...60 { model.moveSelectedLayer(to: NormalizedPoint(x: 0.5 + Double(step) / 300, y: start.center.y)) }
        model.endGesture(.move)
        #expect(abs(try #require(model.selectedLayer).center.x - 0.7) < 1e-9)
        #expect(model.selectedLayer?.center.y == start.center.y)

        model.beginGesture(.resize)
        model.beginGesture(.rotate)
        model.resizeSelectedLayer(to: 0.2)
        #expect(model.rotateSelectedLayer(to: 88))
        model.endGesture(.resize)
        #expect(!model.rotateSelectedLayer(to: 80))
        #expect(model.rotateSelectedLayer(to: 88))
        model.endGesture(.rotate)
        #expect(model.selectedLayer?.rotationDegrees == 90)
        #expect(abs(try #require(model.selectedLayer).center.x - 0.7) < 1e-9)
        #expect(model.renderCount == renders)

        model.undo()
        #expect(model.selectedLayer?.size == start.size && model.selectedLayer?.rotationDegrees == 30)
        model.undo()
        #expect(model.selectedLayer == start)
        // A touch that moved nothing is no step.
        model.beginGesture(.move)
        model.endGesture(.move)
        #expect(model.canRedo)
        #expect(model.renderCount == renders)

        model.select(nil)
        #expect(model.renderCount == renders + 1)
    }

    /// AC-42: with another layer selected, a magnifier and strokes stay in
    /// the picture; the selected layer never is.
    @Test func whatThePreviewCarries() {
        let caption = PhotoOverlay.text(), loupe = PhotoOverlay.magnifier(), box = PhotoOverlay.shape(.rectangle)
        let layers = [caption, loupe, .drawing(nil), box]
        let kinds = { (id: UUID?) in MarkupModel.layersInPreview(layers, selected: id).map(\.kind) }
        #expect(kinds(nil) == layers.map(\.kind))
        #expect(kinds(caption.id) == [.magnifier, .drawing])
        #expect(kinds(loupe.id) == [.drawing])
        #expect(kinds(layers[2].id) == [.magnifier])
    }

    // MARK: Text and presets

    /// AC-50, AC-51: the picture reads the values, the edit keeps the tokens.
    @Test func tokensStayInTheEdit() {
        let model = model()
        model.addText()
        model.commitText("{camera} · {focal} · {aperture}")
        #expect(model.recipe.overlays.map(\.text) == ["{camera} · {focal} · {aperture}"])
        #expect(model.exportRecipe.overlays.map(\.text) == ["X-T5 · 56mm · f/1.4"])
        #expect(model.displayName(of: model.recipe.overlays[0]) == "X-T5 · 56mm · f/1.4")
        #expect(model.resolved("{iso}") == model.tokens.iso)
    }

    /// AC-66: a preset brings all its layers, on top, with ids of their own.
    @Test func aPresetIsAddedOnTop() async throws {
        let bench = try await bench()
        defer { bench.clean() }
        let model = bench.model
        #expect(model.preset(named: "Credit") == nil)
        model.addText()
        model.commitText("{camera}")
        model.addImage(id: UUID(), assetIdentifier: nil)
        let preset = try #require(model.preset(named: " Credit "))
        #expect(preset.name == "Credit" && preset.sourceAspect == 1.5 && preset.layers.count == 2)
        model.apply(preset)
        model.apply(preset)
        #expect(model.recipe.overlays.count == 6)
        #expect(Set(model.recipe.overlays.map(\.id)).count == 6)
        #expect(model.recipe.overlays.map { $0.signaturePresetID == preset.id } == [false, false, true, true, true, true])
        #expect(model.recipe.overlays[2].text == "{camera}")
        model.undo()
        #expect(model.recipe.overlays.count == 4)
    }

    // MARK: What was there before

    /// AC-74: a crop, a turn and an adjustment made before come through, in
    /// the preview and in the file.
    @Test func anEarlierEditSurvivesASave() async throws {
        var earlier = PhotoEditRecipe.identity
        earlier.crop.quarterTurns = 1
        earlier.crop.rect = NormalizedRect(x: 0, y: 0, width: 1, height: 0.5)
        earlier.adjustments.exposure = -1
        let bench = try await bench(earlier)
        defer { bench.clean() }
        let model = bench.model
        #expect(!model.hasChanges)
        // 600×400 turned is 400×600, its top half 400×300.
        #expect(abs(try #require(model.aspect) - 4.0 / 3) < 0.01)
        #expect(model.shortEdgePixels == 300)
        let plain = await model.saveCopy(format: .jpeg, metadata: .all)
        model.addShape(.rectangle)
        #expect(model.recipe.crop == earlier.crop && model.recipe.adjustments == earlier.adjustments)
        let marked = await model.saveCopy(format: .jpeg, metadata: .all)
        guard case .file(let first) = plain?.result, case .file(let second) = marked?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        for url in [first, second] {
            let size = try Self.pixels(url)
            #expect(size.width == 400 && size.height == 300)
        }
        #expect(try Data(contentsOf: first) != Data(contentsOf: second))
    }

    /// The saved edit stays whole on the other file of a RAW + JPEG pair:
    /// Markup has no Crop to make it again.
    @Test func theOtherFileOfAPairKeepsTheEdit() {
        var saved = PhotoEditRecipe.identity
        saved.source = .rendered
        saved.crop.quarterTurns = 1
        saved.overlays = [.text()]
        let opened = MarkupModel.startingRecipe(saved: saved, source: .raw, filename: "A.RAF", turns: 0)
        #expect(opened.crop == saved.crop && opened.overlays == saved.overlays)
        #expect(opened.source == .raw && opened.sourceFilename == "A.RAF")
    }

    /// A caption on a photo turned a quarter turn breaks its lines where it
    /// did: its box is measured along the edge the text runs on.
    @Test func aTurnedCaptionKeepsItsBox() throws {
        var saved = PhotoEditRecipe.identity
        var caption = PhotoOverlay.text()
        caption.text = "A caption long enough to run onto a second line of the photo, and a third"
        caption.size = 0.08
        saved.overlays = [caption]
        let wide = CGRect(x: 0, y: 0, width: 600, height: 400), tall = CGRect(x: 0, y: 0, width: 400, height: 600)
        let box = { (layer: PhotoOverlay, extent: CGRect) in
            TextOverlayLayout.textContentSize(for: layer, resolvedText: layer.text, extent: extent, shortEdge: 400)
        }
        for turns in 0..<4 {
            let turned = try #require(MarkupModel.startingRecipe(saved: saved, source: .rendered, filename: nil, turns: turns).overlays.first)
            #expect(abs(turned.rotationDegrees) == Double([0, 90, 180, 90][turns]))
            #expect(box(turned, turns % 2 == 0 ? wide : tall) == box(caption, wide))
        }
        // Turned by hand in Markup, it runs along the height too.
        let model = model()
        model.addText()
        model.commitText(caption.text)
        #expect(model.rotateSelectedLayer(to: 90))
        #expect(TextOverlayLayout.maximumWidth(for: try #require(model.selectedLayer), extent: wide) == 400 * 0.9)
    }

    /// An edit that does not read, or not all of it, is not opened: a save would drop the rest.
    @Test func anUnreadableEditIsNotOpened() async throws {
        let bench = try await bench(.identity, isWhole: false)
        defer { bench.clean() }
        guard case .other(let message) = bench.model.loadFailure else {
            Issue.record("opened")
            return
        }
        #expect(message == MarkupModel.UnreadableEdit().errorDescription)
        bench.model.addShape(.oval)
        #expect(await bench.model.saveCopy(format: .jpeg, metadata: .all) == nil)
    }

    // MARK: Saving a folder photo

    /// AC-88, AC-44, AC-78, AC-79: two saves are two numbered files, the
    /// original's bytes stay, hidden layers are left out, and the metadata
    /// asked for is what is in them.
    @Test func aFolderPhotoGetsNewFiles() async throws {
        let bench = try await bench()
        defer { bench.clean() }
        let model = bench.model
        let hash = SHA256.hash(data: try Data(contentsOf: bench.original))
        #expect(!model.canChangePhoto)
        let bare = await model.saveCopy(format: .jpeg, metadata: .noLocation)
        model.addShape(.rectangle)
        model.updateSelectedLayer { $0.isFilled = true }
        model.toggleVisibility(try #require(model.selectedLayerID))
        #expect(model.hasChanges)
        let hidden = await model.saveCopy(format: .jpeg, metadata: .noMetadata)
        #expect(!model.hasChanges)
        guard case .file(let first) = bare?.result, case .file(let second) = hidden?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        #expect(first.lastPathComponent == "DSCF4127 (edited).jpg")
        #expect(second != first && second.lastPathComponent.hasPrefix("DSCF4127 (edited"))
        #expect(SHA256.hash(data: try Data(contentsOf: bench.original)) == hash)
        let properties = try [first, second].map { url in
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        }
        let camera = properties.map { ($0[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String }
        #expect(camera == ["X-T5", nil])
        #expect(properties.allSatisfy { $0[kCGImagePropertyGPSDictionary] == nil })
        // The hidden box left the picture as it was.
        let middle = try [first, second].map { url in
            try #require(CIImage(contentsOf: url)).applyingFilter("CIAreaAverage", parameters: [:])
        }.map { image -> [UInt8] in
            var pixel = [UInt8](repeating: 0, count: 4)
            CIContext().render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                               colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            return pixel
        }
        #expect(zip(middle[0], middle[1]).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
    }

    /// AC-47: a logo with a clear background leaves the photo seen around it.
    @Test func aClearLogoStaysClearInTheCopy() async throws {
        let bench = try await bench()
        defer { bench.clean() }
        let store = OverlayImageStore()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let logo = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 30, y: 30, width: 30, height: 30))
        }
        let id = try store.store(pngData: try #require(logo.pngData()))
        defer { store.remove(id: id) }
        guard case .file(let plain) = await bench.model.saveCopy(format: .jpeg, metadata: .all)?.result else {
            Issue.record("not saved: \(bench.model.errorMessage ?? "-")")
            return
        }
        bench.model.addImage(id: id, assetIdentifier: nil)
        bench.model.updateSelectedLayer {
            $0.size = 0.5
            $0.center = .center
        }
        guard case .file(let marked) = await bench.model.saveCopy(format: .jpeg, metadata: .all)?.result else {
            Issue.record("not saved: \(bench.model.errorMessage ?? "-")")
            return
        }
        let context = CIContext()
        func pixel(_ url: URL, _ x: Int, _ y: Int) throws -> [Int] {
            var bytes = [UInt8](repeating: 0, count: 4)
            context.render(try #require(CIImage(contentsOf: url)), toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            return bytes.prefix(3).map(Int.init)
        }
        let middle = try pixel(marked, 300, 200)
        #expect(middle[0] > 200 && middle[1] < 60 && middle[2] < 60, "\(middle)")
        // Inside the logo's box, on its clear part.
        let clear = try zip(pixel(marked, 300 - 60, 200 - 60), pixel(plain, 300 - 60, 200 - 60)).map { abs($0 - $1) }
        #expect(clear.allSatisfy { $0 <= 6 }, "\(clear)")
    }

    /// AC-55: a font this device does not have draws in another one, and is said to.
    @Test func aFontThatIsNotHereIsSubstituted() {
        let model = model()
        model.addText()
        model.commitText("Kyoto")
        model.updateSelectedLayer {
            $0.fontPostScriptName = "NoSuchFont-Bold"
            $0.fontFamilyName = "No Such Font"
        }
        #expect(TextOverlayLayout.resolvedFont(for: model.selectedLayer!, pointSize: 20).didSubstitute)
        #expect(PhotoRenderService.rasterizedOverlayImage(model.exportRecipe.overlays, extent: CGRect(x: 0, y: 0, width: 600, height: 400)) != nil)
    }

    /// AC-68: the caption drawn live over the photo and the one in the
    /// picture sit on the same pixels, so it does not jump when let go of.
    @Test(arguments: [0.0, 30]) func letGoOfTheCaptionStaysWhereItIs(_ degrees: Double) throws {
        let model = model()
        model.addText()
        model.commitText("{camera} · Kyoto\nsecond line")
        model.updateSelectedLayer {
            $0.size = 0.09
            $0.center = NormalizedPoint(x: 0.42, y: 0.61)
        }
        model.rotateSelectedLayer(to: degrees)
        let rect = CGRect(x: 0, y: 0, width: 600, height: 400)
        let live = ImageRenderer(content: EditorOverlayProxyLayer(controller: model, imageRect: rect, images: [:], selectedID: model.selectedLayerID)
            .frame(width: rect.width, height: rect.height))
        live.scale = 1
        let baked = PhotoRenderService.applyOverlays(model.exportRecipe.overlays, to: CIImage(color: .clear).cropped(to: rect))
        let boxes = try [try #require(live.cgImage), try #require(CIContext().createCGImage(baked, from: rect))].map(Self.inkBox)
        for (a, b) in zip(boxes[0], boxes[1]) { #expect(abs(a - b) <= 1, "\(boxes)") }
        #expect(boxes[0][2] - boxes[0][0] > 100)
    }

    /// The least and most x and y with anything drawn on them.
    private static func inkBox(_ image: CGImage) throws -> [Int] {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var box = [width, height, -1, -1]
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] > 100 {
                box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
            }
        }
        return box
    }

    /// AC-95: a 48MP photo with a stroke across it, a caption and a loupe
    /// saves at full size; how far the app's memory rises is bounded.
    @Test func a48MPSaveStaysInMemory() async throws {
        let bench = try await bench(width: 8064, height: 6048)
        defer { bench.clean() }
        let model = bench.model
        model.addMagnifier()
        model.addText()
        model.commitText("{camera} · 48MP")
        model.addDrawing()
        model.setStrokes(Self.strokes(8), canvasSize: Self.canvas, in: try #require(model.selectedLayerID))
        await model.settlePreview()
        _ = await FootprintSampler.waitForQuietProcess()
        let before = FootprintSampler.current(), sampler = FootprintSampler()
        sampler.start()
        let saved = await model.saveCopy(format: .jpeg, metadata: .all)
        let peak = sampler.stop()
        guard case .file(let url) = saved?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        let size = try Self.pixels(url)
        #expect(size.width == 8064 && size.height == 6048)
        let rise = Int64(peak) - Int64(before)
        print("FOOTPRINT 48MP Markup save: +\(rise / 1_048_576) MB over \(before / 1_048_576) MB")
        #expect(rise < 900 << 20)
    }

    /// AC-60: a tap beside a layer hides its frame; touching the layer brings it back.
    @Test func touchingALayerBringsItsFrameBack() throws {
        let model = model()
        model.addShape(.oval)
        let id = try #require(model.selectedLayerID)
        #expect(model.pickedLayerID == id)
        model.isSelectionBoxHidden = true
        #expect(model.pickedLayerID == nil && model.selectedLayerID == id)
        model.pickLayer(id)
        #expect(!model.isSelectionBoxHidden && model.pickedLayerID == id)
    }

    /// AC-91: a folder that cannot be written says so; the layers stay.
    @Test func aReadOnlyFolderKeepsTheLayers() async throws {
        let bench = try await bench()
        defer { bench.clean() }
        bench.model.addShape(.oval)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: bench.folder.path)
        #expect(await bench.model.saveCopy(format: .jpeg, metadata: .all) == nil)
        #expect(bench.model.errorMessage?.isEmpty == false)
        #expect(bench.model.recipe.overlays.count == 1 && bench.model.hasChanges && bench.model.canUndo && !bench.model.isSaving)
        #expect(try FileManager.default.contentsOfDirectory(atPath: bench.folder.path).filter { $0.contains("edited") }.isEmpty)
    }
}
