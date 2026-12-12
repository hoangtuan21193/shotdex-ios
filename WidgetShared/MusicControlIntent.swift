#if os(iOS)
import AppIntents
import MediaPlayer
import WidgetKit

/// A button on the photo widget's Music line (FS-08.04 §5e).
///
/// Runs where it is tapped — the widget extension — so the Home Screen keeps
/// focus and ShotDex does not open. It asks WidgetKit for a fresh timeline
/// once the player has moved, so the line shows the new song.
struct MusicControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Control Apple Music"
    static let isDiscoverable = false

    @Parameter(title: "Action")
    var action: MusicControlAction

    init() {}

    init(_ control: MusicControl) {
        action = MusicControlAction(control)
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard MPMediaLibrary.authorizationStatus() == .authorized else {
            // Access was taken away since the buttons were drawn: redraw so
            // the line asks for it again instead of keeping dead buttons.
            WidgetCenter.shared.reloadAllTimelines()
            return .result()
        }
        let player = MPMusicPlayerController.systemMusicPlayer
        switch action {
        case .previous: player.skipToPreviousItem()
        case .next: player.skipToNextItem()
        case .playPause:
            if player.playbackState == .playing { player.pause() } else { player.play() }
        }
        // The player reports the new song a moment after the skip; redrawing
        // straight away would show the one just left.
        try? await Task.sleep(for: .milliseconds(400))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

enum MusicControlAction: String, AppEnum {
    case previous, playPause, next

    init(_ control: MusicControl) {
        switch control {
        case .previous: self = .previous
        case .playPause: self = .playPause
        case .next: self = .next
        }
    }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Music Action"
    static let caseDisplayRepresentations: [MusicControlAction: DisplayRepresentation] = [
        .previous: "Previous Track",
        .playPause: "Play or Pause",
        .next: "Next Track",
    ]
}
#endif
