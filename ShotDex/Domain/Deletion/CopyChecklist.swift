import Foundation

/// The copy checklist of a deletion from All Photos, an album or an
/// unfiltered Cull (FS-19.04 §1, boards `PH_DeleteCopies`,
/// `IP_DeleteCopies`, `DI_DeleteCopies`): one row per copy for one photo,
/// one row per source for several. Checked by default: the copy each photo
/// opens from; the others are backups, unchecked. Absent when no photo has
/// two copies.
struct CopyChecklist: Equatable, Sendable {
    struct Row: Equatable, Sendable, Identifiable {
        /// The copy (one photo) or the source (several photos).
        let id: String
        let sourceId: String
        let sourceName: String
        /// The source as a row names it: "Photos Library", "NAS Home (hide)".
        let name: String
        /// "T7 RAW Archive › RAW/2026-09-27", "Photos Library", "NAS Home (hide)".
        let title: String
        /// One photo, a file copy: the folder inside its source.
        let folder: String?
        /// `photos` · `file` · `server` (the copy's kind).
        let kind: String
        /// `photos` · `folder` · `drive` · `server` (the source's kind).
        let sourceKind: String
        let destination: DeletionDestination
        /// Photos with a copy in this row.
        let count: Int
        /// Of those, how many open from this row's copy.
        let openingCount: Int
        let copyIds: [String]
    }

    enum State: Equatable, Sendable { case on, off, mixed }

    /// Every copy of each photo, `[photo][copy]`, the opening copy first.
    let copies: [[DeletionTarget]]
    let rows: [Row]
    /// Copy ids the deletion removes as the checklist stands.
    private(set) var chosen: Set<String>

    /// nil when every photo has one copy: then there is nothing to choose.
    /// `photosOnly`: selected Photos items with no copy row yet (not
    /// indexed) — listed under Photos Library like any Photos copy, so the
    /// person sees and can untick them.
    init?(copies real: [[DeletionTarget]], photosOnly: [String] = []) {
        guard real.contains(where: { $0.count > 1 }) else { return nil }
        let photosName = real.joined().first { $0.sourceId == PhotoLibrarySource.id }?.sourceName ?? "Photos Library"
        let copies = real + photosOnly.map { id in
            [DeletionTarget(photoId: id, copyId: Self.photosOnlyPrefix + id, sourceId: PhotoLibrarySource.id,
                            sourceName: photosName, kind: "photos", sourceKind: "photos", photoKitId: id,
                            relativePath: nil, pairedPath: nil, destination: .recentlyDeleted)]
        }
        self.copies = copies
        let opening = Set(copies.compactMap(\.first?.copyId))
        chosen = opening
        if copies.count == 1, let only = copies.first {
            rows = only.map { copy in
                Row(id: copy.copyId, sourceId: copy.sourceId, sourceName: copy.sourceName,
                    name: Self.title(copy, withPath: false), title: Self.title(copy, withPath: true), folder: Self.folder(copy), kind: copy.kind,
                    sourceKind: copy.sourceKind, destination: copy.destination, count: 1,
                    openingCount: opening.contains(copy.copyId) ? 1 : 0, copyIds: [copy.copyId])
            }
            return
        }
        // Several photos: a row per source, in the order sources first appear.
        var order: [String] = []
        var bySource: [String: [DeletionTarget]] = [:]
        for copy in copies.joined() {
            if bySource[copy.sourceId] == nil { order.append(copy.sourceId) }
            bySource[copy.sourceId, default: []].append(copy)
        }
        rows = order.compactMap { sourceId in
            guard let group = bySource[sourceId], let first = group.first else { return nil }
            return Row(id: sourceId, sourceId: sourceId, sourceName: first.sourceName,
                       name: Self.title(first, withPath: false), title: Self.title(first, withPath: false), folder: nil, kind: first.kind,
                       sourceKind: first.sourceKind, destination: first.destination,
                       count: Set(group.map(\.photoId)).count,
                       openingCount: group.filter { opening.contains($0.copyId) }.count,
                       copyIds: group.map(\.copyId))
        }
    }

    /// "T7 RAW Archive › RAW/2026-09-27", "Photos Library", "NAS Home (hide)".
    static func title(_ copy: DeletionTarget, withPath: Bool) -> String {
        if case .hide = copy.destination {
            return String(localized: "\(copy.sourceName) (hide)", comment: "Deletion checklist: a server copy, which is hidden rather than deleted")
        }
        if withPath, let folder = folder(copy) { return "\(copy.sourceName) › \(folder)" }
        return copy.sourceName
    }

    private static func folder(_ copy: DeletionTarget) -> String? {
        guard copy.kind != "photos", let path = copy.relativePath else { return nil }
        let folder = (path as NSString).deletingLastPathComponent
        return folder.isEmpty ? nil : folder
    }

    func state(_ row: Row) -> State {
        let picked = row.copyIds.filter(chosen.contains).count
        return picked == 0 ? .off : picked == row.copyIds.count ? .on : .mixed
    }

    /// Off → on, mixed → on, on → off.
    mutating func toggle(_ row: Row) {
        if state(row) == .on { chosen.subtract(row.copyIds) } else { chosen.formUnion(row.copyIds) }
    }

    /// Marks the stand-in copy of a Photos item that has no copy row yet.
    static let photosOnlyPrefix = "photos-only:"

    /// The copies the deletion removes, per photo; a photo with none is left
    /// out, and so are the not-indexed Photos items (`chosenPhotosOnly`).
    var selected: [[DeletionTarget]] {
        copies.map { $0.filter { chosen.contains($0.copyId) && !$0.copyId.hasPrefix(Self.photosOnlyPrefix) } }
            .filter { !$0.isEmpty }
    }

    /// The not-indexed Photos items still checked: they go with the Photos part.
    var chosenPhotosOnly: [String] {
        copies.joined().filter { $0.copyId.hasPrefix(Self.photosOnlyPrefix) && chosen.contains($0.copyId) }.map(\.photoId)
    }

    /// Photos with every copy checked: they leave ShotDex.
    var leaving: Int {
        copies.filter { !$0.isEmpty && $0.allSatisfy { chosen.contains($0.copyId) } }.count
    }

    /// The plan of what is checked, not-indexed Photos items included.
    func plan(selection: MixedDeletionPlan.Selection, trashName: String? = nil) -> MixedDeletionPlan {
        let destinations = selected.map { $0.map(\.destination) }
            + chosenPhotosOnly.map { _ in [DeletionDestination.recentlyDeleted] }
        var plan = MixedDeletionPlan(photos: destinations, selection: selection)
        if let trashName { plan.trashName = trashName }
        return plan
    }
}
