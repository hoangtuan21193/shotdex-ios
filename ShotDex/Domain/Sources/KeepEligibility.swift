import Foundation

/// Which photos Keep on This Mac takes (intent 2026-10-19-keep-offline,
/// question 7): on a Mac a Photos Library item and a file in a folder on
/// this Mac are already here, so only a photo whose copies are all on an
/// external drive or a server is worth a kept copy. iOS keeps every source
/// and does not ask this.
enum KeepEligibility {
    /// `sourceKinds` are the kinds of a photo's visible copies (`photos` ·
    /// `folder` · `drive` · `server`). Keepable when one copy is on a drive or
    /// a server and none is on this Mac already.
    static func isKeepableOnMac<S: Sequence>(sourceKinds: S) -> Bool where S.Element == String {
        var isAway = false
        for kind in sourceKinds {
            switch kind {
            case "photos", "folder": return false
            case "drive", "server": isAway = true
            default: continue
            }
        }
        return isAway
    }

    /// The gate a keep passes after the free week (FS-27 §3.2): a copy
    /// opened from a server is a download (`Keep on This iPhone` for a
    /// server photo), one from a drive is a copy to this device; a Photos
    /// Library or folder copy is already this device's and stays free.
    /// `openSourceKinds` are the source kinds of the copies the keep would
    /// fetch (the copy each photo opens). Server wins: its sentence names
    /// the server, and the follow-up says browsing goes on.
    static func paidAction<S: Sequence>(openSourceKinds: S) -> PaidAction? where S.Element == String {
        let kinds = Set(openSourceKinds)
        if kinds.contains("server") { return .keepServerPhoto }
        if kinds.contains("drive") { return .copyFromDrive }
        return nil
    }
}

/// What a Keep on This Mac request holds once the selection is read: the
/// photos it keeps, and the ones it leaves out and why — the sheet says so,
/// never a silent no-op.
struct KeepSelection: Sendable, Equatable {
    /// Photos to keep, in the order asked.
    var keepable: [String] = []
    /// Of `keepable`, the videos (by the index's media type).
    var videoIds: Set<String> = []
    /// Left out: a copy is in Photos Library or a folder on this Mac.
    var alreadyLocal = 0
    /// Left out: kept already (on this Mac, waiting or failed).
    var alreadyKept = 0
    /// Of `keepable`, the name of the drive or server most of them are on;
    /// nil when they come from several.
    var sourceName: String?
}
