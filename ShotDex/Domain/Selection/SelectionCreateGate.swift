import Foundation

/// What Create Collage and Create Video say when a selection holds items they
/// cannot use (row 22i9). Both are made from Photos Library assets only, so
/// photos in a folder, on a drive or on a server drop out — and so do RAWs iOS
/// cannot read that the user chose to skip. Before, the row stayed enabled and
/// a tap did nothing at all, or opened with fewer photos than were picked.
/// Now it is never silent: it asks before leaving anything out, or says why it
/// cannot open.
enum SelectionCreateGate {
    enum Kind: Equatable {
        case collage
        case video
    }

    /// An alert's words. `continueTitle` nil: it cannot open, OK only.
    struct Notice: Equatable {
        var title: String
        var message: String
        var continueTitle: String?
    }

    /// The fewest and most items each one takes.
    static func range(of kind: Kind) -> ClosedRange<Int> {
        switch kind {
        case .collage: CollageTemplateCatalog.supportedCounts
        case .video: 1...Int.max
        }
    }

    /// `picked`: what the user picked that the command counts (images for
    /// Collage, everything for Video). `usable`: how many of those it can
    /// open with. Nil: opens without asking.
    /// `skippedUnreadable`: RAWs iOS cannot read that the user chose to skip
    /// — named in the reason when they are why too few are left.
    static func notice(_ kind: Kind, picked: Int, usable: Int, skippedUnreadable: Int = 0) -> Notice? {
        let leftOut = max(0, picked - usable)
        let range = range(of: kind)
        if usable < range.lowerBound {
            return Notice(
                title: cannotTitle(kind),
                message: tooFewMessage(kind, fromOtherSources: leftOut > 0, skippedUnreadable: skippedUnreadable > 0),
                continueTitle: nil
            )
        }
        if kind == .collage, usable > range.upperBound {
            return Notice(
                title: cannotTitle(kind),
                message: String(localized: "A collage takes up to \(range.upperBound) photos.", comment: "Create Collage refused: too many photos picked"),
                continueTitle: nil
            )
        }
        guard leftOut > 0 else { return nil }
        switch kind {
        case .collage:
            return Notice(
                title: String(AttributedString(localized: "Create Collage with ^[\(usable) Photo](inflect: true)?", comment: "Create Collage: asks before leaving out photos from other sources").characters),
                message: String(AttributedString(localized: "Only photos in Photos Library go into a collage. ^[\(leftOut) photo](inflect: true) from other sources will be left out.", comment: "Create Collage: how many picked photos from folders, drives or servers are left out").characters),
                continueTitle: String(localized: "Create Collage", comment: "Create Collage: go on without the photos from other sources")
            )
        case .video:
            return Notice(
                title: String(AttributedString(localized: "Create Video with ^[\(usable) Item](inflect: true)?", comment: "Create Video: asks before leaving out items from other sources").characters),
                message: String(AttributedString(localized: "Only photos and videos in Photos Library go into a video. ^[\(leftOut) item](inflect: true) from other sources will be left out.", comment: "Create Video: how many picked items from folders, drives or servers are left out").characters),
                continueTitle: String(localized: "Create Video", comment: "Create Video: go on without the items from other sources")
            )
        }
    }

    private static func cannotTitle(_ kind: Kind) -> String {
        switch kind {
        case .collage: String(localized: "Can't Create Collage", comment: "Create Collage refused: alert title")
        case .video: String(localized: "Can't Create Video", comment: "Create Video refused: alert title")
        }
    }

    /// Picked ids neither in `usableIds` nor shaped like a Photos Library id
    /// (`…/L0/001`): photos in a folder, on a drive or on a server, whose ids
    /// are bare UUIDs. A Photos id that did not come back (deleted, or out of
    /// a limited selection) is not one of these.
    static func otherSourceCount(pickedIds: [String], usableIds: Set<String>) -> Int {
        pickedIds.filter { !usableIds.contains($0) && !$0.contains("/") }.count
    }

    private static func tooFewMessage(_ kind: Kind, fromOtherSources: Bool, skippedUnreadable: Bool) -> String {
        if !fromOtherSources, skippedUnreadable {
            return switch kind {
            case .collage: String(localized: "A collage needs at least 2 photos iOS can read.", comment: "Create Collage refused: too few photos left after skipping RAWs iOS can't read")
            case .video: String(localized: "A video needs at least 1 photo or video iOS can read.", comment: "Create Video refused: nothing left after skipping RAWs iOS can't read")
            }
        }
        return switch (kind, fromOtherSources) {
        case (.collage, true):
            String(localized: "A collage needs at least 2 photos in Photos Library. Photos in folders, on drives and on servers can't go into a collage.", comment: "Create Collage refused: fewer than 2 picked photos are in Photos Library")
        case (.collage, false):
            String(localized: "A collage needs at least 2 photos.", comment: "Create Collage refused: fewer than 2 photos left")
        case (.video, true):
            String(localized: "A video is made from photos and videos in Photos Library. Items in folders, on drives and on servers can't go into a video.", comment: "Create Video refused: nothing picked is in Photos Library")
        case (.video, false):
            String(localized: "A video needs at least 1 photo or video.", comment: "Create Video refused: nothing left to use")
        }
    }
}
