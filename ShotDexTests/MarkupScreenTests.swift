import Foundation
import PencilKit
import Photos
import ShotDexKit
import Testing
import UIKit
@testable import ShotDex

/// FS-05 — what the Markup screen shows and does around `MarkupModel`.
@MainActor
@Suite(.serialized) struct MarkupScreenTests {
    private func model() -> MarkupModel {
        MarkupModel(origin: .asset(PHAsset()), service: PhotoEditingService(), metadata: MarkupModelTests.metadata)
    }

    /// AC-41: an arrow is a stroke; a rectangle can be filled.
    @Test func onlyClosedShapesOfferFilled() {
        #expect(!MarkupRow.rows(for: .shape(.arrow)).contains(.filled))
        #expect(!MarkupRow.rows(for: .shape(.line)).contains(.filled))
        var rectangle = PhotoOverlay.shape(.rectangle)
        #expect(MarkupRow.rows(for: rectangle).contains(.filled))
        #expect(MarkupRow.rows(for: rectangle).contains(.value(.thickness)))
        rectangle.isFilled = true
        #expect(!MarkupRow.rows(for: rectangle).contains(.value(.thickness)))
    }

    /// FS-05.01 §6: the whole table is there, whatever the board draws first.
    @Test(arguments: [[], MarkupMetrics.rail.first, MarkupMetrics.split.first, MarkupMetrics.inspector.first])
    func everyRowIsOnEveryDevice(first: [MarkupValue]) {
        let text = MarkupRow.rows(for: .text(), first: first)
        let values: [MarkupValue] = [.opacity, .outline, .shadow, .width, .leading, .tracking, .rotate, .across, .down]
        #expect(Array(text.prefix(4)) == [.font, .color, .content, .style])
        #expect(text.count == 4 + values.count)
        #expect(Set(text.dropFirst(4)) == Set(values.map(MarkupRow.value)))
        #expect(Array(text.dropFirst(4).prefix(first.count)) == first.map(MarkupRow.value))
        #expect(MarkupRow.rows(for: .magnifier(), first: first).contains(.value(.zoom)))
        #expect(MarkupRow.rows(for: .drawing(nil), first: first) == [.value(.rotate)])
    }

    /// AC-26, AC-36, AC-37: no layers shows the grid whatever was open.
    @Test func withoutLayersThereIsOnlyTheGrid() {
        #expect(MarkupChrome.shown(.settings, hasLayers: false) == .add)
        #expect(MarkupChrome.shown(.settings, hasLayers: true) == .settings)
        #expect(MarkupChrome.shown(.add, hasLayers: true) == .add)
        #expect(MarkupChrome.shown(nil, hasLayers: false) == nil)
    }

    @Test func recentColorsAreNewestFirstAndSix() {
        let chrome = MarkupChrome()
        for step in 0..<8 { chrome.rememberRecentColor(OverlayColor(white: Double(step) / 10)) }
        chrome.rememberRecentColor(OverlayColor(white: 0.5))
        #expect(chrome.recentColors.count == 6)
        #expect(chrome.recentColors.first == OverlayColor(white: 0.5))
        #expect(chrome.recentColors.filter { $0 == OverlayColor(white: 0.5) }.count == 1)
    }

    /// AC-53: the token goes where the caret is, not at the end.
    @Test func aTokenGoesInAtTheCaret() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let field = UITextView(frame: CGRect(x: 0, y: 0, width: 300, height: 80))
        window.rootViewController?.view.addSubview(field)
        field.text = "Shot on today"
        #expect(field.becomeFirstResponder())
        field.selectedRange = NSRange(location: 7, length: 0)
        #expect(TokenInsertion.atCaret("{camera}"))
        #expect(field.text == "Shot on {camera} today")
        #expect(field.selectedRange.location == 16)
        field.resignFirstResponder()
        #expect(!TokenInsertion.atCaret("{camera}"))
    }

    /// Loading a layer's strokes, and an Undo, are not something drawn.
    @Test func strokesGivenToTheCanvasAreNotDrawn() throws {
        let pen = EditorDrawSession()
        var drawn = 0
        pen.onStrokeCommitted = { drawn += 1 }
        let coordinator = EditorDrawingCanvas.Coordinator(session: pen)
        let canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        pen.load(data: MarkupModelTests.strokes(2), canvasSize: canvas.bounds.size)
        canvas.drawing = pen.drawing
        coordinator.canvasViewDrawingDidChange(canvas)
        #expect(drawn == 0)
        canvas.drawing = try PKDrawing(data: MarkupModelTests.strokes(3))
        coordinator.canvasViewDrawingDidChange(canvas)
        #expect(drawn == 1)
        #expect(pen.drawing.strokes.count == 3)
    }

    /// Rotate on a drawing turns its strokes about the middle of the photo.
    @Test func rotatingADrawingTurnsItsStrokes() throws {
        let model = model()
        model.addDrawing()
        let id = try #require(model.selectedLayerID)
        model.setStrokes(MarkupModelTests.strokes(1), canvasSize: CGSize(width: 300, height: 200), in: id)
        let before = try PKDrawing(data: #require(model.selectedLayer?.drawing).data).bounds
        model.beginGesture(.value)
        for degrees in [30.0, 60, 90] { model.rotateSelectedLayer(to: degrees) }
        model.endGesture(.value)
        let after = try PKDrawing(data: #require(model.selectedLayer?.drawing).data).bounds
        #expect(model.selectedLayer?.rotationDegrees == 90)
        #expect(abs(after.height - before.width) < 4 && abs(after.width - before.height) < 4)
        model.undo()
        #expect(model.selectedLayer?.rotationDegrees == 0)
        #expect(try PKDrawing(data: #require(model.selectedLayer?.drawing).data).bounds == before)
    }

    /// Two arrows are told apart, and restacking does not rename them.
    @Test func layersKeepTheirNumbers() {
        let model = model()
        model.addShape(.arrow)
        model.addShape(.arrow)
        model.addMagnifier()
        #expect(model.recipe.overlays.map(model.displayName(of:)) == ["Arrow 1", "Arrow 2", "Magnifier 1"])
        model.moveLayers(fromDisplay: [2], toDisplay: 0)
        #expect(model.recipe.overlays.map(model.displayName(of:)) == ["Arrow 2", "Magnifier 1", "Arrow 1"])
    }

    @Test func resetStyleKeepsWhatTheLayerSaysAndWhereItIs() throws {
        let model = model()
        model.addText()
        model.commitText("Hello")
        let id = try #require(model.selectedLayerID)
        model.updateSelectedLayer {
            $0.isBold = true
            $0.outlineWidth = 0.05
            $0.center = NormalizedPoint(x: 0.2, y: 0.3)
            $0.size = 0.2
        }
        model.resetStyle(id)
        let layer = try #require(model.selectedLayer)
        #expect(layer.text == "Hello" && layer.size == 0.2 && layer.center == NormalizedPoint(x: 0.2, y: 0.3))
        #expect(layer.isBold == PhotoOverlay.text().isBold && layer.outlineWidth == 0)
        model.undo()
        #expect(model.selectedLayer?.outlineWidth == 0.05)
    }

    /// A shadow that is turned on can be seen.
    @Test func turningTheShadowOnGivesItBlurAndOffset() {
        var layer = PhotoOverlay.text()
        layer.shadowOpacity = 0
        layer.shadowRadius = 0
        layer.shadowOffsetY = 0
        MarkupValue.shadow.set(40, in: &layer)
        #expect(layer.shadowOpacity == 0.4 && layer.shadowRadius > 0 && layer.shadowOffsetY > 0)
    }

    /// FS-05.01 §6: which panel each display gets.
    @Test func eachDisplayGetsItsPanel() {
        #expect(MarkupScreen.layout(for: CGSize(width: 402, height: 778), isPad: false, isDuoInner: false) == .panel)
        #expect(MarkupScreen.layout(for: CGSize(width: 382, height: 678), isPad: false, isDuoInner: false) == .panel)
        #expect(MarkupScreen.layout(for: CGSize(width: 867, height: 669), isPad: false, isDuoInner: true) == .rail)
        #expect(MarkupScreen.layout(for: CGSize(width: 669, height: 951), isPad: false, isDuoInner: false) == .split)
        #expect(MarkupScreen.layout(for: CGSize(width: 1376, height: 1008), isPad: true, isDuoInner: false) == .inspector)
        #expect(MarkupScreen.layout(for: CGSize(width: 1032, height: 1352), isPad: true, isDuoInner: false) == .inspector)
        #expect(MarkupScreen.layout(for: CGSize(width: 375, height: 1008), isPad: true, isDuoInner: false) == .panel)
    }
}
