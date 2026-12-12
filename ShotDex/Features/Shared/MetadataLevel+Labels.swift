import Foundation
import ShotDexKit

extension MetadataLevel {
    /// The level's name, the same in Settings, Share, Save and Resize
    /// (FS-08.06 §6).
    var title: LocalizedStringResource {
        switch self {
        case .all: "All Metadata"
        case .noLocation: "No Location"
        case .noMetadata: "No Metadata"
        }
    }

    /// What the copy keeps, in one line: the Duo's Metadata list has room
    /// for a line under each name and none for the segmented control's
    /// three words side by side.
    var detail: LocalizedStringResource {
        switch self {
        case .all: "Camera, lens, date and place"
        case .noLocation: "Everything but where it was taken"
        case .noMetadata: "Only what the picture needs, and your name"
        }
    }
}
