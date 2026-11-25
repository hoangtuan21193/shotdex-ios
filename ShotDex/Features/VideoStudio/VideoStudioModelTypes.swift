import CoreGraphics
import Foundation
import QuartzCore
import ShotDexKit

// Value types `VideoStudioModel` keeps, out of the view files that draw
// them, so the model builds for every device the studio ships on — the Mac
// included (FS-18.04 §5). Views stay per platform.

/// One row of the timeline, in the order they stack: overlay lanes above the
/// video lane, music lanes below it.
enum VideoTimelineLane: Hashable {
    /// C1, the caption lane (FS-12.14), above the text lanes.
    case captions
    case overlay(Int)
    case video
    case music(Int)

    var systemImage: String {
        switch self {
        case .captions: "captions.bubble"
        case .overlay: "textformat"
        case .video: "film"
        case .music: "music.note"
        }
    }

    /// What the lane holds, in the words the rest of the studio uses for it.
    var name: String {
        switch self {
        // "Text" with no context reads as an SMS in half the languages this
        // ships in; every one of these says which lane it names.
        case .captions: VideoStudioCopy.captions
        case .overlay: String(localized: "Text", comment: "Video Studio timeline lane: the text and sticker overlay track")
        case .video: String(localized: "Video", comment: "Video Studio timeline lane: the video and photo clip track")
        case .music: String(localized: "Music", comment: "Video Studio timeline lane: the music track")
        }
    }

    /// `T1` / `V1` / `A1`, numbered the way an NLE numbers tracks: from one,
    /// per kind, in the order they stack.
    var badge: String {
        switch self {
        case .captions: "C1"
        case .overlay(let index): "T\(index + 1)"
        case .video: "V1"
        case .music(let index): "A\(index + 1)"
        }
    }

    /// The lane as its switches name it — "Video", "Music 2" — so a second
    /// lane's Lock is not read as the first one's.
    var switchName: String {
        switch self {
        case .captions: name
        case .overlay(let index): index == 0 ? name : "\(name) \(index + 1)"
        case .video: name
        case .music(let index): index == 0 ? name : "\(name) \(index + 1)"
        }
    }
}

/// Stops a clip's SwiftUI tap from firing at the end of a press the
/// timeline's long-press already owns (FS-12.11 AC-16: held 0.4 s and let
/// go is nothing, not a selection). The tap gesture lives in the hosted
/// content, where a UIKit recognizer on the scroll view cannot make it
/// fail, so the press leaves word here and the tap asks before acting.
///
/// A reference, not view state: the press's callback and the tap land in
/// the same run-loop turn, before any render could hand back a new value.
@MainActor
final class TimelinePressGate {
    private var heldClip: UUID?
    private var isHolding = false
    private var heldAt: CFTimeInterval = 0
    private var releasedAt: CFTimeInterval = 0

    /// How long after a press ends its clip's tap is still the press's.
    static let window: CFTimeInterval = 0.4
    /// A hold that never reported its end (a gesture the system took over)
    /// stops swallowing taps after this long.
    static let staleHold: CFTimeInterval = 3

    func began(on clip: UUID, now: CFTimeInterval = CACurrentMediaTime()) {
        heldClip = clip
        isHolding = true
        heldAt = now
    }

    func ended(now: CFTimeInterval = CACurrentMediaTime()) {
        isHolding = false
        releasedAt = now
    }

    /// Whether a tap on `clip` is the tail of a press: if so it is
    /// swallowed, once.
    func swallowsTap(on clip: UUID, now: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        let holds = isHolding && now - heldAt < Self.staleHold
        guard heldClip == clip, holds || now - releasedAt < Self.window else { return false }
        heldClip = nil
        return true
    }
}

/// One media item picked to start a project or add a clip: the library
/// identifier plus the clip kind the model needs to build a `VideoClip`.
struct VideoMediaPick: Identifiable, Equatable, Sendable {
    let assetID: String
    let kind: VideoClipKind
    /// A video's length as the library knows it, before its media loads.
    var duration: Double?
    var id: String { assetID }
}

/// The hold-drag from the Media grid in progress (FS-12.09 §5): what the
/// finger carries, where it is in window coordinates, and the seam it would
/// land on. Screen state — never part of the project or of undo.
struct VideoMediaDrag: Equatable {
    var picks: [VideoMediaPick]
    /// The finger, in window coordinates.
    var location: CGPoint
    /// The cell it was lifted from, for the flight back on a cancel.
    var origin: CGRect
    /// The seam under the finger, when it is over a drop target.
    var target: Target?
    /// Flying back to the grid after a cancelled drop.
    var isReturning = false

    struct Target: Equatable {
        let boundary: MediaInsertMath.Boundary
        /// The white line, in window coordinates: the lane's height (or the
        /// overview strip's) at the seam's x.
        let line: CGRect
    }
}

/// Where a timeline-shaped drop target sits on screen and how its x maps to
/// time — the timeline's lanes (playhead in the middle, `pps` points a
/// second) or the overview strip (the whole project across its width).
struct VideoDropGeometry: Equatable {
    enum Mapping: Equatable {
        case timeline(playheadX: CGFloat, pointsPerSecond: CGFloat)
        case overview(totalDuration: Double)
    }

    /// The region a drop is accepted in, window coordinates.
    var frame: CGRect
    /// The band the insertion line spans — the video lane, or the strip.
    var lineBand: CGRect
    var mapping: Mapping

    func time(atX x: CGFloat, currentTime: Double) -> Double {
        switch mapping {
        case let .timeline(playheadX, pps):
            pps > 0 ? currentTime + Double((x - playheadX) / pps) : currentTime
        case let .overview(total):
            frame.width > 0 ? Double((x - frame.minX) / frame.width) * total : 0
        }
    }

    func x(atTime time: Double, currentTime: Double) -> CGFloat {
        switch mapping {
        case let .timeline(playheadX, pps):
            playheadX + CGFloat(time - currentTime) * pps
        case let .overview(total):
            total > 0 ? frame.minX + frame.width * CGFloat(time / total) : frame.minX
        }
    }
}

/// Whether the preview can play, and whether its failure has been said
/// (FS-12.01 §8). Every edit rebuilds the preview item; one that fails the
/// same way each time brings the alert once, then the stage shows a quiet
/// "Preview unavailable" in place until an item plays again.
struct VideoPreviewHealth: Equatable {
    /// The newest item failed: the stage says so in place.
    private(set) var isUnavailable = false
    /// The failure was said since a preview last played.
    private(set) var hasReportedFailure = false

    /// An item failed. True when this failure is the one to say aloud.
    mutating func itemFailed() -> Bool {
        isUnavailable = true
        guard !hasReportedFailure else { return false }
        hasReportedFailure = true
        return true
    }

    /// An item is ready to play: the placeholder goes, and the next
    /// failure is new.
    mutating func itemReady() {
        isUnavailable = false
        hasReportedFailure = false
    }
}
