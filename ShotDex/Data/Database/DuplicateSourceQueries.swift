import Foundation
import GRDB

/// The Source popup of Duplicates (FS-19.04 §4): groups are found and kept
/// per source, and the popup shows one source's or every source's side by
/// side — never a group that mixes two.
struct DuplicateSourceQueries: Sendable {
    let database: AppDatabase

    struct SourceGroup: Equatable, Sendable {
        let sourceId: String
        let group: DuplicateGroup
    }

    /// The sources the popup offers: those with a scan or a photo with two
    /// copies inside them, Photos Library first.
    func sources() throws -> [(id: String, name: String)] {
        try database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT s.id, s.name FROM sources s
                WHERE EXISTS (SELECT 1 FROM duplicate_scan_state d WHERE d.sourceId = s.id)
                   OR EXISTS (SELECT 1 FROM photo_copies c WHERE c.sourceId = s.id AND c.missingSince IS NULL AND c.isHidden = 0
                              GROUP BY c.photoId HAVING COUNT(*) > 1)
                ORDER BY s.kind != 'photos', s.createdAt, s.id
                """).map { (id: $0["id"], name: $0["name"]) }
        }
    }

    /// The cached groups of one source, or of all of them (`sourceId` nil),
    /// each tagged with the source it belongs to.
    func groups(sourceId: String?) throws -> [SourceGroup] {
        let ids = try sourceId.map { [$0] } ?? sources().map(\.id)
        let store = PerceptualHashStore(database: database)
        return try ids.flatMap { id in
            (try store.cachedGroups(sourceId: id) ?? []).map { SourceGroup(sourceId: id, group: $0) }
        }
    }

    /// What Duplicates shows of every source but Photos Library (FS-19.04
    /// §4, AC-44 / AC-72): each file or server source's own groups, and the
    /// photos with two identical copies inside one source as Exact groups.
    /// Members are named so that no id is shared with Photos or with
    /// another source — a photo with copies in A and B can sit in a group
    /// of each — and `members` says which photo, source and file each is.
    func sourceSide(hasTrash: @escaping @Sendable (_ sourceId: String) -> Bool = { _ in true }) throws -> DuplicateSourceSide {
        let options = try sources().map { DuplicateSourceOption(id: $0.id, name: $0.name) }
        var side = DuplicateSourceSide(sources: options)
        let store = PerceptualHashStore(database: database)
        for option in options where option.id != PhotoLibrarySource.id {
            // Only photos with a copy here that is present and not hidden:
            // a member whose file went to the Trash leaves the group.
            let present = try database.reader.read { db in
                try String.fetchSet(db, sql: """
                    SELECT DISTINCT photoId FROM photo_copies
                    WHERE sourceId = ? AND missingSince IS NULL AND isHidden = 0
                    """, arguments: [option.id])
            }
            for group in try store.cachedGroups(sourceId: option.id) ?? [] {
                let members = group.members.filter { present.contains($0.assetId) }.map { photo -> HashedPhoto in
                    var member = photo
                    member.assetId = DuplicateSourceSide.memberId(photoId: photo.assetId, sourceId: option.id)
                    side.members[member.assetId] = DuplicateFileMember(photoId: photo.assetId, sourceId: option.id, copy: nil)
                    return member
                }
                guard members.count > 1 else { continue }
                let tagged = DuplicateGroup(members: members, kind: group.kind, sourceSet: group.sourceSet)
                side.groups.append(tagged)
                side.sourceOfGroup[tagged.id] = option.id
            }
        }
        let exact = try ExactCopyGroupQueries(database: database, hasTrash: hasTrash).groups()
        let facts = try database.reader.read { db in
            try Row.fetchAll(db, sql: """
                SELECT assetId, width, height, fileSize, creationDate FROM photo_metadata
                WHERE assetId IN (\(databaseQuestionMarks(count: max(1, exact.count))))
                """, arguments: StatementArguments(exact.isEmpty ? [""] : exact.map(\.photoId)))
        }
        let factsById = Dictionary(facts.map { ($0["assetId"] as String, $0) }, uniquingKeysWith: { first, _ in first })
        for copies in exact where side.sources.contains(where: { $0.id == copies.sourceId }) {
            let row = factsById[copies.photoId]
            let members = copies.copies.map { copy -> HashedPhoto in
                side.members[copy.copyId] = DuplicateFileMember(photoId: copy.photoId, sourceId: copy.sourceId, copy: copy)
                return HashedPhoto(assetId: copy.copyId, hash: PerceptualHash(bits: 0), width: row?["width"], height: row?["height"],
                                   fileSize: row?["fileSize"], creationDate: row?["creationDate"], isFavorite: false,
                                   originalFilename: copy.relativePath)
            }
            // Copy order puts the copy it opens from first: the one to keep.
            let group = DuplicateGroup(members: members, kind: .exact)
            side.groups.append(group)
            side.sourceOfGroup[group.id] = copies.sourceId
            side.titles[group.id] = copies.title
        }
        return side
    }

    /// Of `members`, those whose copy is gone from its source — moved to the
    /// Trash, removed or hidden — after a deletion ran.
    func goneMembers(_ members: [String: DuplicateFileMember]) throws -> Set<String> {
        guard !members.isEmpty else { return [] }
        return try database.reader.read { db in
            var gone: Set<String> = []
            for (id, member) in members {
                let present: Bool
                if let copy = member.copy {
                    present = try Bool.fetchOne(db, sql: """
                        SELECT EXISTS(SELECT 1 FROM photo_copies WHERE id = ? AND missingSince IS NULL AND isHidden = 0)
                        """, arguments: [copy.copyId]) ?? false
                } else {
                    present = try Bool.fetchOne(db, sql: """
                        SELECT EXISTS(SELECT 1 FROM photo_copies WHERE photoId = ? AND sourceId = ? AND missingSince IS NULL AND isHidden = 0)
                        """, arguments: [member.photoId, member.sourceId]) ?? false
                }
                if !present { gone.insert(id) }
            }
            return gone
        }
    }

    static let allSources = String(localized: "All Sources", comment: "Duplicates and Statistics: the Source popup's every-source choice")
    /// The footnote cut to what a phone's menu row shows in three lines.
    static let menuNote = String(localized: "Groups stay inside one source. Copies in other sources are left alone.",
                                 comment: "Duplicates: the note under the Source popup's choices on iPhone, iPad and Duo")
    static let footnote = String(localized: "Groups stay inside one source. An identical copy in another source is the same photo (matched by content hash): it is counted once and never offered for deletion.",
                                 comment: "Duplicates: under the Source popup")
}

/// One choice of the Source popup.
struct DuplicateSourceOption: Equatable, Hashable, Sendable, Identifiable {
    let id: String
    let name: String
}

/// A member of a group outside Photos Library: which photo it is, in which
/// source, and — for one copy of an Exact copies group — which file.
struct DuplicateFileMember: Equatable, Sendable {
    let photoId: String
    let sourceId: String
    /// The file of an Exact copies group; nil for a member of a source's
    /// Similar or Burst group, whose copy in `sourceId` is the one that goes.
    let copy: DeletionTarget?
}

/// Everything Duplicates shows beyond Photos Library (`sourceSide`).
struct DuplicateSourceSide: Equatable, Sendable {
    /// The popup's choices, Photos Library first; the popup shows with two or more.
    var sources: [DuplicateSourceOption] = []
    var groups: [DuplicateGroup] = []
    /// Group id → the source it lives in. A group not here is Photos Library's.
    var sourceOfGroup: [String: String] = [:]
    /// Exact copies groups: "2 identical copies of DSC04512.ARW · both on T7 RAW Archive".
    var titles: [String: String] = [:]
    /// Member id → the photo, source and file it stands for.
    var members: [String: DuplicateFileMember] = [:]

    static let empty = DuplicateSourceSide()

    /// A source's group member: the photo's id would collide with the same
    /// photo in another source's group.
    static func memberId(photoId: String, sourceId: String) -> String { "\(sourceId)|\(photoId)" }

    func sourceId(ofGroup id: String) -> String { sourceOfGroup[id] ?? PhotoLibrarySource.id }

    func sourceName(_ id: String) -> String? { sources.first { $0.id == id }?.name }
}
