import Foundation

/// Which sources came online between two looks at their stored statuses —
/// the moment their waiting `.xmp` sidecars are written (FS-19.02 §7,
/// AC-30). A drive plugged back in, a folder whose access came back, a
/// server that answers again.
enum SourceOnlineTransition {
    /// Online now and not online before. The first look (`previous` nil,
    /// a launch) counts every online source: a change made in the last
    /// session to a drive that was away then is written now, and a
    /// read-only volume is tried again (FS-19.02 §5).
    static func cameOnline(previous: [String: SourceRowText.Status]?,
                           current: [String: SourceRowText.Status]) -> [String] {
        current.compactMap { id, status in
            status == .online && previous?[id] != .online ? id : nil
        }
        .sorted()
    }
}
