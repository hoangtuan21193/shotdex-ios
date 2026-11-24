import CoreGraphics
import Foundation
import Testing
@testable import ShotDex

/// FS-01.05b §4 (C1), FS-21 AC-41 — what counts as a draft in Advanced Search.
@Suite struct AdvancedSearchDraftTests {
    private func iso(_ value: Double) -> SmartAlbumRule {
        SmartAlbumRule(field: .iso, op: .greaterThan, number: value)
    }

    @Test func blankRowJustAddedIsNoDraft() {
        let opened = SmartAlbumQuery(rules: [SmartAlbumRule()])
        var current = opened
        current.rules.append(SmartAlbumRule())
        #expect(!AdvancedSearchDraft.hasChanges(opened: opened, current: current))
    }

    /// AC-41 / 05b AC-22: one condition added to an empty sheet.
    @Test func oneConditionIsADraft() {
        let opened = SmartAlbumQuery(rules: [SmartAlbumRule()])
        let current = SmartAlbumQuery(rules: [iso(3200)])
        #expect(AdvancedSearchDraft.hasChanges(opened: opened, current: current))
    }

    /// 05b AC-25: reopened with two conditions, nothing touched.
    @Test func untouchedQueryIsNoDraft() {
        let opened = SmartAlbumQuery(rules: [iso(3200), iso(800)])
        #expect(!AdvancedSearchDraft.hasChanges(opened: opened, current: opened))
    }

    @Test func matchModeChangeIsADraft() {
        let opened = SmartAlbumQuery(matchMode: .all, rules: [iso(3200), iso(800)])
        var current = opened
        current.matchMode = .any
        #expect(AdvancedSearchDraft.hasChanges(opened: opened, current: current))
    }

    @Test func editedBackIsNoDraft() {
        let opened = SmartAlbumQuery(rules: [iso(3200)])
        var current = opened
        current.rules[0].number = 6400
        current.rules[0].number = 3200
        #expect(!AdvancedSearchDraft.hasChanges(opened: opened, current: current))
    }
}

/// FS-21.02 §2, AC-51 — the frame's Recents row: six cards, 150–200pt each.
@Suite struct FrameSearchRecentsTests {
    @Test(arguments: [1016.0, 656.0, 1376.0, 700.0])
    func sixCardsWithinTheBand(width: Double) {
        let card = FrameSearchModel.recentCardWidth(contentWidth: width, margin: 20, spacing: 12)
        let count = CGFloat(FrameSearchModel.recentCardCount(contentWidth: width, margin: 20, spacing: 12))
        #expect(card >= 150 && card <= 200)
        // The row fits its content area (R1 review: six 150pt cards overran 656).
        #expect(count * card + (count - 1) * 12 + 40 <= width + 0.5)
    }

    /// 1016pt content (inspector closed, landscape 13"): six cards fit;
    /// 656 (inspector open) holds three.
    @Test func sixFitAt1016() {
        #expect(FrameSearchModel.recentCardCount(contentWidth: 1016, margin: 20, spacing: 12) == 6)
        #expect(FrameSearchModel.recentCardCount(contentWidth: 656, margin: 20, spacing: 12) == 3)
        let card = FrameSearchModel.recentCardWidth(contentWidth: 1016, margin: 20, spacing: 12)
        #expect(6 * card + 5 * 12 + 40 <= 1016 + 0.5)
    }
}
