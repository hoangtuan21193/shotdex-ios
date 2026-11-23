import Testing
@testable import ShotDex

/// FS-18.01 §4, AC-2 and AC-3: the Mac sidebar hides below 1100pt (1280pt
/// with the inspector open) and comes back when widened, unless the user hid it.
@Suite struct MacSidebarAutoHideTests {
    /// AC-2: 1440 → 1090 hides the sidebar; back to 1110 shows it again.
    @Test func narrowHidesAndWideningGivesItBack() {
        var rule = MacSidebarAutoHide()
        let r1 = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        #expect(r1 == nil)
        let r2 = rule.layoutChanged(width: 1090, inspectorOpen: false, sidebarShown: true)
        #expect(r2 == .hide)
        rule.sidebarChanged(shown: false)
        let r3 = rule.layoutChanged(width: 1095, inspectorOpen: false, sidebarShown: false)
        #expect(r3 == nil)
        let r4 = rule.layoutChanged(width: 1110, inspectorOpen: false, sidebarShown: false)
        #expect(r4 == .show)
        rule.sidebarChanged(shown: true)
        let r5 = rule.layoutChanged(width: 1200, inspectorOpen: false, sidebarShown: true)
        #expect(r5 == nil)
    }

    /// 1100 itself is wide enough: the line is "narrower than".
    @Test func thresholdIsExclusive() {
        var rule = MacSidebarAutoHide()
        let r6 = rule.layoutChanged(width: 1100, inspectorOpen: false, sidebarShown: true)
        #expect(r6 == nil)
        let r7 = rule.layoutChanged(width: 1099.5, inspectorOpen: false, sidebarShown: true)
        #expect(r7 == .hide)
    }

    /// AC-3: at 1240 the inspector opening hides the sidebar; closing it gives it back.
    @Test func inspectorRaisesTheLineTo1280() {
        var rule = MacSidebarAutoHide()
        let r8 = rule.layoutChanged(width: 1240, inspectorOpen: false, sidebarShown: true)
        #expect(r8 == nil)
        let r9 = rule.layoutChanged(width: 1240, inspectorOpen: true, sidebarShown: true)
        #expect(r9 == .hide)
        rule.sidebarChanged(shown: false)
        let r10 = rule.layoutChanged(width: 1240, inspectorOpen: false, sidebarShown: false)
        #expect(r10 == .show)
        rule.sidebarChanged(shown: true)
        let r11 = rule.layoutChanged(width: 1300, inspectorOpen: true, sidebarShown: true)
        #expect(r11 == nil)
    }

    /// Hidden by the user: widening never brings it back.
    @Test func userHiddenStaysHidden() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        rule.sidebarChanged(shown: false)
        let r12 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: false)
        #expect(r12 == nil)
        let r13 = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: false)
        #expect(r13 == nil)
        #expect(rule.isHiddenByUser)
    }

    /// Auto-hidden, then the user shows it in the narrow window: it stays
    /// until the window crosses the line again.
    @Test func userShowsInNarrowWindowStays() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        let r14 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: true)
        #expect(r14 == .hide)
        rule.sidebarChanged(shown: true)
        let r15 = rule.layoutChanged(width: 1040, inspectorOpen: false, sidebarShown: true)
        #expect(r15 == nil)
        let r16 = rule.layoutChanged(width: 1200, inspectorOpen: false, sidebarShown: true)
        #expect(r16 == nil)
        let r17 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: true)
        #expect(r17 == .hide)
    }

    /// Hidden by width, then hidden again by the user (a no-op on screen):
    /// still width's, so widening gives it back.
    @Test func ourOwnHideIsNotTheUsers() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        _ = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: true)
        rule.sidebarChanged(shown: false)
        #expect(!rule.isHiddenByUser)
        let r18 = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: false)
        #expect(r18 == .show)
    }

    /// A page had the window; it gives back a shown sidebar in a window now
    /// narrow: the first look hides it, without a crossing.
    @Test func pageGivingBackLooksAfresh() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        rule.pageTookWindow()
        rule.sidebarChanged(shown: true)
        let r19 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: true)
        #expect(r19 == .hide)
    }

    /// A page gives back a narrow window: the sidebar comes back hidden, and
    /// widening (not the user) owns it.
    @Test func pageGivingBackNarrowStaysHiddenForWidth() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        rule.pageTookWindow()
        let r20 = rule.pageGaveBackNarrow()
        #expect(r20)
        rule.sidebarChanged(shown: false)
        #expect(!rule.isHiddenByUser)
        let r21 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: false)
        #expect(r21 == nil)
        let r22 = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: false)
        #expect(r22 == .show)
    }

    /// Shown by the user in a narrow window, then a page opens and closes:
    /// the sidebar comes back shown.
    @Test func userShownNarrowSurvivesAPage() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        let r23 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: true)
        #expect(r23 == .hide)
        rule.sidebarChanged(shown: false)
        rule.sidebarChanged(shown: true)
        rule.pageTookWindow()
        let r24 = rule.pageGaveBackNarrow()
        #expect(!r24)
        let r25 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: true)
        #expect(r25 == nil)
    }

    /// Hidden by the user, a page opens and closes, the window widens: still hidden.
    @Test func userHiddenSurvivesAPageAndWidening() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: true)
        rule.sidebarChanged(shown: false)
        rule.pageTookWindow()
        rule.sidebarChanged(shown: false)
        let r26 = rule.layoutChanged(width: 1050, inspectorOpen: false, sidebarShown: false)
        #expect(r26 == nil)
        let r27 = rule.layoutChanged(width: 1440, inspectorOpen: false, sidebarShown: false)
        #expect(r27 == nil)
    }

    /// Hidden by the user at 1200: toggling the inspector never shows it.
    @Test func inspectorTogglesLeaveAUserHiddenSidebar() {
        var rule = MacSidebarAutoHide()
        _ = rule.layoutChanged(width: 1200, inspectorOpen: false, sidebarShown: true)
        rule.sidebarChanged(shown: false)
        for open in [true, false, true, false] {
            let r28 = rule.layoutChanged(width: 1200, inspectorOpen: open, sidebarShown: false)
            #expect(r28 == nil)
        }
        #expect(rule.isHiddenByUser)
    }

    /// Opened narrow: the very first look hides it.
    @Test func firstLookInANarrowWindowHides() {
        var rule = MacSidebarAutoHide()
        let r29 = rule.layoutChanged(width: 1024, inspectorOpen: false, sidebarShown: true)
        #expect(r29 == .hide)
    }
}
