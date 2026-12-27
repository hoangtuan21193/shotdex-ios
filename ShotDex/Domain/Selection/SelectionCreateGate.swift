import Foundation

/// What Create Collage says when a selection holds photos it cannot use (row
/// 22i9). A collage is made from Photos Library assets only, so photos in a
/// folder, on a drive or on a server drop out — and so do RAWs iOS cannot read
/// that the user chose to skip. Before, the row stayed enabled and a tap did
/// nothing at all, or opened with fewer photos than were picked. Now it is
/// never silent: it asks before leaving anything out, or says why it cannot
/// open.
enum SelectionCreateGate {
    /// An alert's words. `continueTitle` nil: it cannot open, OK only.
    struct Notice: Equatable {
        var title: String
        var message: String
        var continueTitle: String?
    }

    /// The fewest and most photos a collage takes.
    static var range: ClosedRange<Int> { CollageTemplateCatalog.supportedCounts }

    /// `picked`: how many images the user picked. `usable`: how many of those
    /// it can open with. Nil: opens without asking.
    /// `skippedUnreadable`: RAWs iOS cannot read that the user chose to skip
    /// — named in the reason when they are why too few are left.
    static func notice(picked: Int, usable: Int, skippedUnreadable: Int = 0) -> Notice? {
        let leftOut = max(0, picked - usable)
        if usable < range.lowerBound {
            return Notice(
                title: cannotTitle,
                message: tooFewMessage(fromOtherSources: leftOut > 0, skippedUnreadable: skippedUnreadable > 0),
                continueTitle: nil
            )
        }
        if usable > range.upperBound {
            return Notice(
                title: cannotTitle,
                message: String(localized: "A collage takes up to \(range.upperBound) photos.", comment: "Create Collage refused: too many photos picked"),
                continueTitle: nil
            )
        }
        guard leftOut > 0 else { return nil }
        return Notice(
            title: String(AttributedString(localized: "Create Collage with ^[\(usable) Photo](inflect: true)?", comment: "Create Collage: asks before leaving out photos from other sources").characters),
            message: String(AttributedString(localized: "Only photos in Photos Library go into a collage. ^[\(leftOut) photo](inflect: true) from other sources will be left out.", comment: "Create Collage: how many picked photos from folders, drives or servers are left out").characters),
            continueTitle: String(localized: "Create Collage", comment: "Create Collage: go on without the photos from other sources")
        )
    }

    /// Picked ids neither in `usableIds` nor shaped like a Photos Library id
    /// (`…/L0/001`): photos in a folder, on a drive or on a server, whose ids
    /// are bare UUIDs. A Photos id that did not come back (deleted, or out of
    /// a limited selection) is not one of these.
    static func otherSourceCount(pickedIds: [String], usableIds: Set<String>) -> Int {
        pickedIds.filter { !usableIds.contains($0) && !$0.contains("/") }.count
    }

    private static var cannotTitle: String {
        String(localized: "Can't Create Collage", comment: "Create Collage refused: alert title")
    }

    private static func tooFewMessage(fromOtherSources: Bool, skippedUnreadable: Bool) -> String {
        if fromOtherSources {
            return String(localized: "A collage needs at least 2 photos in Photos Library. Photos in folders, on drives and on servers can't go into a collage.", comment: "Create Collage refused: fewer than 2 picked photos are in Photos Library")
        }
        if skippedUnreadable {
            return String(localized: "A collage needs at least 2 photos iOS can read.", comment: "Create Collage refused: too few photos left after skipping RAWs iOS can't read")
        }
        return String(localized: "A collage needs at least 2 photos.", comment: "Create Collage refused: fewer than 2 photos left")
    }
}
