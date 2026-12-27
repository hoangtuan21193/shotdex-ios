import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

/// FS-05.01 §6, FS-03.13 AC-34…AC-36 — what the Markup panel lists.
@MainActor
struct MarkupPhonePanelTests {
    /// FS-03.13 AC-35. The three alignment buttons are each read by name.
    @Test func alignmentsHaveNames() {
        #expect(OverlayTextAlignment.allCases.map(\.accessibilityName) == ["Align left", "Align center", "Align right"])
    }

    /// FS-03.13 AC-34. Dragging a row: where it lands, and the offset the
    /// move is told.
    @Test func aDraggedRowLandsWhereItIsDropped() {
        #expect(EditorLayerOrder.destination(from: 2, offset: -80, rowHeight: 40, count: 3) == 0)
        #expect(EditorLayerOrder.moveOffset(from: 2, to: 0) == 0)
        // Downwards the drop slot counts past the row itself.
        #expect(EditorLayerOrder.moveOffset(from: 0, to: 2) == 3)
        #expect(EditorLayerOrder.destination(from: 0, offset: 500, rowHeight: 40, count: 3) == 2)
    }

    /// FS-03.13 AC-36. The layer grid has every kind once, in 13c §1's
    /// order; Pen makes one drawing layer at once; the ink page lists every
    /// ink of the list, and choosing one is what the pen then draws with.
    @Test func everyInkIsReachable() {
        #expect(MarkupKind.gridOrder.map(\.title) == [
            "Text", "Image", "Sign", "Pen", "Marker",
            "Rectangle", "Oval", OverlayShapeStyle.speechBubble.displayName, "Arrow", "Line", "Magnifier",
        ])
        #expect(Set(MarkupKind.gridOrder).count == MarkupKind.gridOrder.count)
        #expect(EditorDrawInk.allCases.map(\.title) == ["Pen", "Marker", "Pencil", "Fountain", "Monoline", "Watercolor", "Crayon"])

        let session = EditorDrawSession()
        var chosen: [EditorDrawInk] = []
        let choice = EditorInkChoice(current: { session.ink }, choose: { session.ink = $0; chosen.append($0) })
        for ink in EditorDrawInk.allCases { choice.choose(ink) }
        #expect(chosen == EditorDrawInk.allCases)
        #expect(session.ink == .crayon)
    }
}
