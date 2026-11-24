import Testing
@testable import ShotDex

/// FS-21.02 §3, FS-21.01 §7 (row 22f2): the viewer's inspector in the iPad
/// frame — I / ⌥⌘I toggle, ⌘I opens it at Get Info, the chrome tap hides it
/// and gives it back, and a rotation across 1100pt turns the column into the
/// 576pt sheet (AC-26, AC-46, AC-62).
@Suite struct ViewerInspectorStateTests {
    /// AC-46: I; I; ⌥⌘I; ⌘I — closed, open, closed, open at Get Info.
    @Test func keysToggleAndGetInfoOpens() {
        var state = ViewerInspectorState(isColumnOpen: true)
        state.handle(.toggle, layout: .pinnedSidebar, isChromeHidden: false)
        #expect(!state.isColumnOpen)
        state.handle(.toggle, layout: .pinnedSidebar, isChromeHidden: false)
        #expect(state.isColumnOpen)
        state.handle(.toggle, layout: .pinnedSidebar, isChromeHidden: false)
        #expect(!state.isColumnOpen)
        #expect(state.getInfoRequest == 0)
        state.handle(.getInfo, layout: .pinnedSidebar, isChromeHidden: false)
        #expect(state.isColumnOpen)
        #expect(state.getInfoRequest == 1)
        // ⌘I again keeps it open and asks for Get Info once more.
        state.handle(.getInfo, layout: .pinnedSidebar, isChromeHidden: false)
        #expect(state.isColumnOpen)
        #expect(state.getInfoRequest == 2)
        #expect(!state.isSheetOpen, "a column window never opens the sheet")
    }

    /// AC-62: hidden with the chrome, the column keeps its open state and
    /// shows again with the chrome; a key that opens it brings the chrome back.
    @Test func chromeHidesAndRestoresTheColumn() {
        var state = ViewerInspectorState(isColumnOpen: true)
        #expect(state.showsColumn(layout: .pinnedSidebar, isChromeHidden: false))
        #expect(!state.showsColumn(layout: .pinnedSidebar, isChromeHidden: true))
        #expect(state.isColumnOpen, "a tap does not close it")
        let bringsChromeBack = state.handle(.toggle, layout: .pinnedSidebar, isChromeHidden: true)
        #expect(bringsChromeBack)
        #expect(state.isColumnOpen, "hidden reads as closed: I opens it")
        var closed = ViewerInspectorState(isColumnOpen: false)
        let getInfoBringsChrome = closed.handle(.getInfo, layout: .pinnedSidebar, isChromeHidden: true)
        #expect(getInfoBringsChrome)
        #expect(closed.isColumnOpen)
        let closingBringsChrome = closed.handle(.toggle, layout: .pinnedSidebar, isChromeHidden: false)
        #expect(!closingBringsChrome)
    }

    /// 700–1099pt: the same keys drive the sheet, and the remembered column
    /// is left alone.
    @Test func portraitUsesTheSheet() {
        var state = ViewerInspectorState(isColumnOpen: false)
        state.handle(.toggle, layout: .overlaySidebar, isChromeHidden: false)
        #expect(state.isSheetOpen)
        #expect(!state.isColumnOpen)
        #expect(!state.showsColumn(layout: .overlaySidebar, isChromeHidden: false))
        state.handle(.toggle, layout: .overlaySidebar, isChromeHidden: false)
        #expect(!state.isSheetOpen)
        state.handle(.getInfo, layout: .overlaySidebar, isChromeHidden: false)
        #expect(state.isSheetOpen)
        // The phone layout has no frame inspector: nothing changes.
        var phone = ViewerInspectorState(isColumnOpen: false)
        let phoneBringsChrome = phone.handle(.toggle, layout: .phone, isChromeHidden: true)
        #expect(!phoneBringsChrome)
        #expect(phone == ViewerInspectorState(isColumnOpen: false))
    }

    /// AC-26: landscape with the column open → portrait shows the sheet over
    /// the same photo; back to landscape the sheet goes and the column is open.
    @Test func rotationMovesBetweenColumnAndSheet() {
        var state = ViewerInspectorState(isColumnOpen: true)
        state.layoutChanged(from: .pinnedSidebar, to: .overlaySidebar)
        #expect(state.isSheetOpen)
        state.layoutChanged(from: .overlaySidebar, to: .pinnedSidebar)
        #expect(!state.isSheetOpen)
        #expect(state.isColumnOpen)
        // A sheet opened in portrait opens the column in landscape.
        var portrait = ViewerInspectorState(isColumnOpen: false, isSheetOpen: true)
        portrait.layoutChanged(from: .overlaySidebar, to: .pinnedSidebar)
        #expect(portrait.isColumnOpen)
        #expect(!portrait.isSheetOpen)
        // A closed column never pops a sheet; the phone layout drops it.
        var closed = ViewerInspectorState(isColumnOpen: false)
        closed.layoutChanged(from: .pinnedSidebar, to: .overlaySidebar)
        #expect(!closed.isSheetOpen)
        // Chrome hidden by a tap: rotating never pops the sheet over the bare photo (R1).
        var bare = ViewerInspectorState(isColumnOpen: true)
        bare.layoutChanged(from: .pinnedSidebar, to: .overlaySidebar, isChromeHidden: true)
        #expect(!bare.isSheetOpen)
        #expect(bare.isColumnOpen, "the column's state is kept for the way back")
        var narrowing = ViewerInspectorState(isColumnOpen: false, isSheetOpen: true)
        narrowing.layoutChanged(from: .overlaySidebar, to: .phone)
        #expect(!narrowing.isSheetOpen)
    }
}
