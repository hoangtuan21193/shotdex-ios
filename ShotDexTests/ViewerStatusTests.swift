import Foundation
import Testing
@testable import ShotDex

/// The viewer lost its two-line info panel (user 2026-11-20): marks and the
/// iCloud state moved into Photo Info's Status section, and a change of marks
/// is confirmed by a toast (FS-01.12 §7, FS-02.03 §3).
struct ViewerStatusTests {
    private let english = Locale(identifier: "en_US")

    @Test func statusRowsCarryMarksAndICloud() {
        let rows = MetadataPanel.statusRows(marks: PhotoMarkSummary(rating: 4, flag: .pick), isOriginalInCloud: true)
        #expect(rows.map(\.id) == ["status.rating", "status.flag", "status.original"])
        #expect(rows[0].value == MarkCopy.stars(4))
        #expect(rows[1].value == MarkCopy.flagWord(.pick))
    }

    @Test func statusRowsSayNoneForAnUnratedPhotoAndSkipAMissingFlag() {
        let rows = MetadataPanel.statusRows(marks: PhotoMarkSummary(rating: 0, flag: nil), isOriginalInCloud: false)
        #expect(rows.map(\.id) == ["status.rating"])
        #expect(rows[0].value == MarkCopy.noRating)
    }

    @Test func noMarksStoreAndALocalOriginalHideTheSection() {
        #expect(MetadataPanel.statusRows(marks: nil, isOriginalInCloud: false).isEmpty)
    }

    @Test func toastNamesTheNewMarksOrSaysNoRating() {
        #expect(MarkCopy.viewerToast(PhotoMarkSummary(rating: 4, flag: .pick), locale: english) == "★★★★☆ · Picked")
        #expect(MarkCopy.viewerToast(PhotoMarkSummary(rating: 0, flag: .reject), locale: english) == "Rejected")
        #expect(MarkCopy.viewerToast(PhotoMarkSummary(rating: 0, flag: nil), locale: english) == "No Rating")
    }
}
