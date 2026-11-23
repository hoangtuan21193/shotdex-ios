import Foundation

/// After a Delete in a group outside Photos Library, which kept file takes
/// which deleted copies' stars, flag and keywords (FS-19.04 §4, AC-60) —
/// `FileMerge.inherit` writes it. An Exact copies group is one photo with
/// two files: nothing passes between them.
struct DuplicateFileMergePlan: Equatable, Sendable {
    /// The kept photo's id (not its member id).
    let keeperPhotoId: String
    /// The member ids marked to go, in group order.
    let donorMemberIds: [String]

    /// One plan per group that loses members and keeps at least one, the
    /// kept one being `keeper(group)` — the card's suggestion or the
    /// user's pick, never a marked member.
    static func plans(
        groups: [DuplicateGroup],
        deleting: Set<String>,
        members: [String: DuplicateFileMember],
        keeper: (DuplicateGroup) -> HashedPhoto?
    ) -> [DuplicateFileMergePlan] {
        groups.compactMap { group in
            guard group.members.allSatisfy({ members[$0.assetId]?.copy == nil && members[$0.assetId] != nil }) else { return nil }
            let donors = group.members.map(\.assetId).filter(deleting.contains)
            guard !donors.isEmpty, let kept = keeper(group), !deleting.contains(kept.assetId),
                  let photoId = members[kept.assetId]?.photoId else { return nil }
            return DuplicateFileMergePlan(keeperPhotoId: photoId, donorMemberIds: donors)
        }
    }

    /// The photos the kept file inherits from: donors that actually went
    /// (a file the Trash refused stays, and gives nothing).
    func donorPhotoIds(gone: Set<String>, members: [String: DuplicateFileMember]) -> [String] {
        donorMemberIds.filter(gone.contains).compactMap { members[$0]?.photoId }.filter { $0 != keeperPhotoId }
    }
}
