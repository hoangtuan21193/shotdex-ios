import CoreGraphics
import Testing
@testable import ShotDex

struct VideoStudioWindowClassTests {
    /// FS-12.03 AC-7, FS-12.07b AC-8: the selection and its ✕ snapshot
    /// live in the model, not in a layout. Clip 2 selected, Speed 2×, the
    /// window changes class (what the screen does then is write the draft);
    /// clip 2 is still selected with its session, and ✕ takes Speed back
    /// to 1×.
    @MainActor
    @Test func aClassChangeKeepsTheSelectionAndItsCancel() {
        let model = VideoStudioModelFixture.model()
        let clip2 = model.recipe.clips[1].id
        model.selectClip(clip2)
        model.pushUndo()
        model.setSpeed(2, for: clip2)
        let session = model.session
        var columns = VideoDeskColumns(isPoolOpen: true, isInspectorOpen: true)
        _ = VideoStudioDeskGeometry.iPadLandscape(.init(
            window: CGSize(width: 1000, height: 800), canvas: CGSize(width: 16, height: 9),
            isPoolOpen: columns.isPoolOpen ?? false, isInspectorOpen: columns.isInspectorOpen
        ))
        model.sceneDidChange()
        _ = VideoStudioDeskGeometry.duoInner(.init(
            window: CGSize(width: 1000, height: 700), canvas: CGSize(width: 16, height: 9),
            isPoolOpen: false, isInspectorOpen: true
        ))
        columns.presentsSheetChanged(from: true, to: true)
        #expect(model.selectedClipID == clip2)
        #expect(model.session == session)
        #expect(columns == VideoDeskColumns(isPoolOpen: true, isInspectorOpen: true))
        model.cancelSession()
        #expect(model.recipe.clips[1].speed == 1)
        #expect(model.selectedClipID == nil)
    }

    /// FS-12.04 AC-2: every layout offers all five tools — iterated over the
    /// layouts and over the tools, compared element by element, not counted.
    @Test func everyLayoutOffersTheFiveAddTools() {
        for windowClass in WindowLayoutClass.allCases {
            let offered = VideoAddTool.addTools(for: windowClass)
            for tool in VideoAddTool.allCases {
                #expect(offered.contains(tool), "\(windowClass) is missing \(tool)")
            }
        }
        // iPad: four inserts in the pool or the dock, Look as the default panel.
        for windowClass in [WindowLayoutClass.iPadLandscape, .iPadPortrait] {
            #expect(VideoAddTool.placement(of: .look, in: windowClass) == .defaultPanel)
            for tool in [VideoAddTool.media, .text, .sticker, .music] {
                #expect(VideoAddTool.placement(of: tool, in: windowClass) != .defaultPanel)
            }
        }
    }
}

/// The five tools while an item is selected (FS-12.04 §5).
@MainActor
struct VideoToolsWhileSelectingTests {
    /// FS-12.04 AC-8 (rule half): on the Duo, inner and cover, the tools go
    /// inert while an item is selected; on the phone the row is replaced; on
    /// an iPad they stay or make way. Iterated over every window class.
    @Test func toolsAreInertWhileSelectingOnTheDuo() {
        for windowClass in WindowLayoutClass.allCases {
            let inert = VideoAddTool.toolsAreInert(in: windowClass, isSelecting: true)
            #expect(inert == (windowClass == .duoInner || windowClass == .duoCover), "\(windowClass)")
            #expect(!VideoAddTool.toolsAreInert(in: windowClass, isSelecting: false))
        }
        #expect(VideoAddTool.selectionBehaviour(in: .phone) == .replacedBySessionFooter)
        #expect(VideoAddTool.selectionBehaviour(in: .iPadLandscape) == .usableCommittingFirst)
        #expect(VideoAddTool.selectionBehaviour(in: .iPadPortrait) == .yieldsToCommands)
    }

    /// iPad landscape: inserting from the pool while clip 2 is selected is
    /// ✓ for clip 2 first — its change stays, its session is over.
    @Test func insertingFromThePoolCommitsTheSelection() {
        let model = VideoStudioModelFixture.model()
        let clip2 = model.recipe.clips[1].id
        model.selectClip(clip2)
        model.setSpeed(2, for: clip2)
        model.appendMedia([VideoMediaPick(assetID: "pool-pick", kind: .photo)])
        #expect(model.session == nil)
        #expect(model.selectedClipID == nil)
        #expect(model.recipe.clips[1].speed == 2)
        #expect(model.recipe.clips.last?.assetID == "pool-pick")
    }
}
