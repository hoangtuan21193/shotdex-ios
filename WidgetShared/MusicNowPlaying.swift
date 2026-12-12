import Foundation
#if os(iOS)
import MediaPlayer
#endif

/// What Apple Music is playing, as the photo widget's Music line needs it
/// (FS-08.04 §5e).
///
/// Only Apple Music: iOS lets an app read and drive the system music player
/// and nothing else, so another app's song is never shown as if it were
/// playing. Plain data, so the line's wording and the reload arithmetic are
/// unit-tested rather than checked on a device with music on it.
struct MusicNowPlaying: Equatable, Sendable {
    enum Access: Equatable, Sendable {
        case allowed, denied, notAsked
    }

    var access: Access
    /// Whether the player has anything queued at all.
    var hasItem = false
    var title: String?
    var artist: String?
    var isPlaying = false
    /// Length of the song, and how far into it the player is — what says
    /// when the widget should look again.
    var duration: TimeInterval?
    var position: TimeInterval?

    /// The song the editor's preview shows when there is no real one to read
    /// (the simulator has no Apple Music), so the line can still be placed
    /// and sized.
    static let sample = MusicNowPlaying(
        access: .allowed,
        hasItem: true,
        title: "Golden Hour",
        artist: "Sample Song",
        isPlaying: true
    )

    /// What the line draws: its words and which buttons sit under them.
    struct Line: Equatable, Sendable {
        var title: String
        var subtitle: String?
        var controls: [MusicControl]
    }

    func line(isCompact: Bool) -> Line {
        guard access == .allowed else {
            // Denied or never asked: either way the fix is in ShotDex, which
            // the widget's tap opens at the Photo Widget row.
            return Line(
                title: String(localized: "Music Access Needed"),
                subtitle: String(localized: "Tap to Allow"),
                controls: []
            )
        }
        guard hasItem else {
            // Says whose player is idle: Spotify may well be playing.
            return Line(
                title: String(localized: "Not Playing"),
                subtitle: String(localized: "Apple Music"),
                controls: [.playPause]
            )
        }
        // A streamed song can come back with no name; the line still says
        // whose player the buttons drive.
        let name = Self.nonEmpty(title) ?? String(localized: "Apple Music")
        return Line(
            title: name,
            subtitle: Self.nonEmpty(artist),
            controls: isCompact ? [.playPause] : [.previous, .playPause, .next]
        )
    }

    /// When the song playing now ends, so the widget redraws with the next
    /// one rather than at its usual step. Nil when nothing is playing or the
    /// player does not say how long the song is.
    func songEnd(after now: Date) -> Date? {
        guard isPlaying, let duration, let position, duration > 0 else { return nil }
        let remaining = duration - position
        guard remaining > 0 else { return nil }
        // A moment past the end, so the player has moved on to the next
        // song by the time the widget reads it again.
        return now.addingTimeInterval(remaining + Self.songChangeMargin)
    }

    static let songChangeMargin: TimeInterval = 2

    /// The shortest wait between two song-driven redraws. WidgetKit gives a
    /// widget a daily budget of reloads; one per three-minute song would
    /// spend it by lunch, and then the photo stops changing too.
    static let minimumSongReload: TimeInterval = 15 * 60

    /// When the timeline should be rebuilt for the song: at its end, but
    /// never sooner than `minimumSongReload`. Nil when nothing is playing.
    func reloadDate(after now: Date) -> Date? {
        guard let end = songEnd(after: now) else { return nil }
        return max(end, now.addingTimeInterval(Self.minimumSongReload))
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }
}

/// One button on the Music line.
enum MusicControl: String, CaseIterable, Sendable {
    case previous, playPause, next

    func symbolName(isPlaying: Bool) -> String {
        switch self {
        case .previous: "backward.fill"
        case .playPause: isPlaying ? "pause.fill" : "play.fill"
        case .next: "forward.fill"
        }
    }

    func accessibilityLabel(isPlaying: Bool) -> String {
        switch self {
        case .previous: String(localized: "Previous Track")
        case .playPause: isPlaying ? String(localized: "Pause") : String(localized: "Play")
        case .next: String(localized: "Next Track")
        }
    }
}

#if os(iOS)
/// Reads the system music player. Main actor: MediaPlayer's player is not
/// safe to touch from anywhere else.
@MainActor
enum MusicNowPlayingReader {
    static var access: MusicNowPlaying.Access {
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    static func read() -> MusicNowPlaying {
        let access = access
        guard access == .allowed else { return MusicNowPlaying(access: access) }
        let player = MPMusicPlayerController.systemMusicPlayer
        guard let item = player.nowPlayingItem else {
            return MusicNowPlaying(access: .allowed)
        }
        return MusicNowPlaying(
            access: .allowed,
            hasItem: true,
            title: item.title,
            artist: item.artist,
            isPlaying: player.playbackState == .playing,
            duration: item.playbackDuration,
            position: player.currentPlaybackTime.isFinite ? player.currentPlaybackTime : nil
        )
    }

    /// Asks for Media Library access — only ever from the Music switch, never
    /// when the app opens (FS-08.04 §5e).
    static func requestAccess() async -> MusicNowPlaying.Access {
        await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { _ in
                Task { @MainActor in continuation.resume(returning: access) }
            }
        }
    }
}
#endif
