import Foundation

/// Why a photo is never marked for the user (FS-06.06 §1, A2): it is a
/// favorite, it carries an edit, or it is in an album the user made. A
/// shortcut (Remove the other N, Quick clean) skips it; the user can still
/// tap its ring.
enum DuplicateProtection: Hashable, Sendable {
    case favorite
    case edited
    case album(String)

    static func of(_ photo: HashedPhoto, traits: [String: DuplicateMemberTraits]) -> DuplicateProtection? {
        let mine = traits[photo.assetId] ?? DuplicateMemberTraits()
        if mine.isFavorite || photo.isFavorite { return .favorite }
        if mine.isEdited || photo.isExportOfEdit { return .edited }
        if let album = mine.albums.first { return .album(album) }
        return nil
    }

    /// "favorite", "edited", "in album" — or "in album Client" when named.
    func text(namingAlbum: Bool) -> String {
        switch self {
        case .favorite: String(localized: "favorite", comment: "Duplicates: why a photo was kept — it is a favorite")
        case .edited: String(localized: "edited", comment: "Duplicates: why a photo was kept — it has an edit")
        case .album(let name):
            namingAlbum
                ? String(localized: "in album \(name)", comment: "Duplicates: why a photo was kept — it is in the named album")
                : String(localized: "in album", comment: "Duplicates: why a photo was kept — it is in an album the user made")
        }
    }

    /// "2 kept: favorite, in album" under a card; "1 kept: in album Mai & Huy"
    /// on a Quick clean row. `nil` when nothing was kept.
    static func keptLine(_ kept: [DuplicateProtection], namingAlbums: Bool) -> String? {
        guard !kept.isEmpty else { return nil }
        var seen: [String] = []
        for reason in kept {
            let text = reason.text(namingAlbum: namingAlbums)
            if !seen.contains(text) { seen.append(text) }
        }
        return String(localized: "\(kept.count) kept: \(seen.joined(separator: ", "))",
                      comment: "Duplicates: how many photos a shortcut left unmarked, and why")
    }
}

/// The note after Move Others to Trash (R, FS-06.06 §14.8) when it skipped
/// photos: "Nothing marked for Trash…" when it marked none, "2 marked for
/// Trash. Kept 1 that is…" when it marked some. `nil` when it skipped none —
/// the red rings already say what happened. Kept (A2) wins over unread in
/// the second sentence: one sentence keeps the banner at two lines.
enum DuplicateMarkOthersNote {
    /// - Parameters:
    ///   - marked: photos the shortcut marked.
    ///   - kept: photos A2 kept (favorite, edited, in an album).
    ///   - unread: photos skipped because their traits could not be read —
    ///     not known to be protected, so never counted as favorites.
    ///   - others: every member but the keeper.
    static func text(marked: Int, kept: Int, unread: Int = 0, others: Int) -> String? {
        if marked == 0 {
            let nothing = String(localized: "Nothing marked for Trash.", comment: "Duplicates note, first sentence: the R shortcut marked no photo")
            if kept > 0, kept == others {
                // Every other photo is protected: say so in one sentence.
                return others == 1
                    ? String(localized: "Nothing marked for Trash. The other photo is a favorite, edited or in an album.",
                             comment: "Duplicates note: the R shortcut marked nothing because the group's only other photo is protected")
                    : String(localized: "Nothing marked for Trash. The other photos are favorites, edited or in albums.",
                             comment: "Duplicates note: the R shortcut marked nothing because every other photo of the group is protected")
            }
            if kept > 0 { return nothing + " " + keptSentence(kept) }
            if unread > 0 { return nothing + " " + uncheckedSentence }
            return nil
        }
        let first = String(localized: "\(marked) marked for Trash.", comment: "Duplicates note, first sentence: how many photos the R shortcut marked for Trash")
        if kept > 0 { return first + " " + keptSentence(kept) }
        // Skipped only because they could not be read: still say so, or
        // the rings hide that some photos were left out (review round 2).
        if unread > 0 { return first + " " + uncheckedSentence }
        return nil
    }

    private static var uncheckedSentence: String {
        String(localized: "ShotDex couldn't check whether the other photos are favorites or in albums.",
               comment: "Duplicates note, second sentence: the R shortcut skipped photos whose favorite/album state could not be read")
    }

    private static func keptSentence(_ kept: Int) -> String {
        String(localized: "Kept \(kept) that are favorites, edited or in albums.",
               comment: "Duplicates note, second sentence: how many photos the R shortcut left unmarked because they are protected")
    }
}

/// What a shortcut would mark in one group: every member but the keeper,
/// minus protected photos.
struct DuplicateRemoval: Equatable, Sendable {
    var remove: [String]
    var kept: [DuplicateProtection]
    var removeBytes: Int

    static func plan(
        members: [HashedPhoto],
        keeper: HashedPhoto,
        traits: [String: DuplicateMemberTraits]
    ) -> DuplicateRemoval {
        var remove: [String] = [], kept: [DuplicateProtection] = [], bytes = 0
        for member in members where member.assetId != keeper.assetId {
            if let reason = DuplicateProtection.of(member, traits: traits) {
                kept.append(reason)
            } else {
                remove.append(member.assetId)
                bytes += member.fileSize ?? 0
            }
        }
        return DuplicateRemoval(remove: remove, kept: kept, removeBytes: bytes)
    }
}

/// One row of the Quick clean sheet (§7.2): a copies group, what it keeps
/// and what it would mark.
struct QuickCleanItem: Identifiable, Equatable, Sendable {
    var id: String { groupId }
    var groupId: String
    var keeperId: String
    var removal: DuplicateRemoval
}

enum QuickClean {
    /// Copies and smaller copies — the same picture, so nothing is lost —
    /// that would mark at least one photo. Brackets never (§5).
    static func items(
        groups: [DuplicateGroup],
        keeper: (DuplicateGroup) -> HashedPhoto?,
        traits: [String: DuplicateMemberTraits]
    ) -> [QuickCleanItem] {
        groups.compactMap { group in
            guard group.kind.isCopy, group.sourceSet == nil, let kept = keeper(group) else { return nil }
            let removal = DuplicateRemoval.plan(members: group.members, keeper: kept, traits: traits)
            guard !removal.remove.isEmpty else { return nil }
            return QuickCleanItem(groupId: group.id, keeperId: kept.assetId, removal: removal)
        }
    }

    /// Photos to mark for the ticked rows.
    static func selection(_ items: [QuickCleanItem], excluding unticked: Set<String>) -> [String] {
        items.filter { !unticked.contains($0.groupId) }.flatMap(\.removal.remove)
    }
}

/// Suggested picks (FS-06.06 §14.5, after Immich's "Deduplicate all"): the
/// Quick clean of look-alikes — only groups whose keeper is **clearly**
/// better, so a shortcut never decides a coin flip.
enum SuggestedPicks {
    /// Whether `keeper` is clearly the one to keep: measured, it beats every
    /// other copy outright on the scoring rule the keeper is picked by (eyes,
    /// then sharpness past the tie ratio, then clipping — no tie); not
    /// measured, it beats every other on the file rule's first three steps:
    /// edited, favourite, a file more than 1% bigger. Photo info and pixel
    /// count alone are ties here.
    static func isClear(
        _ group: DuplicateGroup,
        keeper: HashedPhoto,
        traits: [String: DuplicateMemberTraits],
        scores: [String: DuplicateQualityScore]
    ) -> Bool {
        if DuplicateReview.isScored(group.members, scores) {
            // Clear when quality alone leaves this one photo.
            let leaders = DuplicateQuality.leaders(of: group.members, scores: scores)
            return leaders.count == 1 && leaders.first?.assetId == keeper.assetId
        }
        func tier(_ photo: HashedPhoto) -> (edited: Bool, favorite: Bool) {
            let trait = traits[photo.assetId] ?? DuplicateMemberTraits()
            return (trait.isEdited || photo.isExportOfEdit, trait.isFavorite || photo.isFavorite)
        }
        let mine = tier(keeper), size = keeper.fileSize ?? 0
        return group.members.allSatisfy { other in
            guard other.assetId != keeper.assetId else { return true }
            let theirs = tier(other)
            if mine.edited != theirs.edited { return mine.edited }
            if mine.favorite != theirs.favorite { return mine.favorite }
            let otherSize = other.fileSize ?? 0
            return size > otherSize && !DuplicateReview.sizesTie(size, otherSize)
        }
    }

    /// Look-alike groups (not bursts, not brackets) with a clear keeper that
    /// would mark at least one photo — protected photos (A2) never marked.
    static func items(
        groups: [DuplicateGroup],
        keeper: (DuplicateGroup) -> HashedPhoto?,
        traits: [String: DuplicateMemberTraits],
        scores: [String: DuplicateQualityScore]
    ) -> [QuickCleanItem] {
        groups.compactMap { group in
            guard group.kind == .similar, group.sourceSet == nil, let kept = keeper(group),
                  isClear(group, keeper: kept, traits: traits, scores: scores) else { return nil }
            let removal = DuplicateRemoval.plan(members: group.members, keeper: kept, traits: traits)
            guard !removal.remove.isEmpty else { return nil }
            return QuickCleanItem(groupId: group.id, keeperId: kept.assetId, removal: removal)
        }
    }
}
