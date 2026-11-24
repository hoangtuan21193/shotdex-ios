import Foundation
import Testing
@testable import ShotDex

/// The selection inspector's words, one set for the Mac and the iPad frame
/// (FS-21.01 §5, board `IP_LibrarySelect`; AC-8, AC-14).
struct SelectionSummaryTextTests {
    private func summary(count: Int, videos: Int = 0, bytes: Int64 = 68_400_000, ratings: ClosedRange<Int>? = nil) -> SelectionSummaryQueries.Summary {
        var summary = SelectionSummaryQueries.Summary()
        summary.count = count
        summary.videoCount = videos
        summary.totalBytes = bytes
        summary.ratings = ratings
        return summary
    }

    /// "5 Photos", "1 Photo", "2 Videos", "7 Items".
    @Test func titleNamesTheKinds() {
        #expect(SelectionSummaryText.title(summary(count: 5)) == "5 Photos")
        #expect(SelectionSummaryText.title(summary(count: 1)) == "1 Photo")
        #expect(SelectionSummaryText.title(summary(count: 2, videos: 2)) == "2 Videos")
        #expect(SelectionSummaryText.title(summary(count: 7, videos: 2)) == "7 Items")
        #expect(SelectionSummaryText.title(count: 3, videoCount: nil) == "3 Items")
    }

    /// The toolbar line gains the size only once this selection is read —
    /// never the size of the last one.
    @Test func toolbarLineWaitsForThisSelection() {
        let read = summary(count: 5)
        let size = ByteCountFormatter.string(fromByteCount: 68_400_000, countStyle: .file)
        #expect(SelectionSummaryText.toolbarLine(count: 5, summary: read) == "5 selected · " + size)
        #expect(SelectionSummaryText.toolbarLine(count: 6, summary: read) == "6 selected")
        #expect(SelectionSummaryText.toolbarLine(count: 5, summary: nil) == "5 selected")
    }

    /// AC-14: one shared rating draws its stars; a mix draws none.
    @Test func commonRating() {
        #expect(SelectionSummaryText.commonRating(summary(count: 1, ratings: 4...4)) == 4)
        #expect(SelectionSummaryText.commonRating(summary(count: 5, ratings: 2...4)) == nil)
        #expect(SelectionSummaryText.commonRating(summary(count: 5)) == nil)
        #expect(SelectionSummaryText.ratingLine(summary(count: 5, ratings: 2...4)) == "Mixed · 2 to 4 stars")
    }

    @Test func flagsAndFavorites() {
        var marks = summary(count: 5)
        marks.picks = 5
        #expect(SelectionSummaryText.commonFlag(marks) == .pick)
        marks.picks = 1
        marks.favorites = 2
        #expect(SelectionSummaryText.commonFlag(marks) == .mixed)
        #expect(SelectionSummaryText.marksLine(marks) == "2 of 5 · 1 picked")
    }
}
