import AVFoundation

/// Shared, reference-counted `.playback` session.
///
/// Without it, unmuting produced no sound at all while the ring/silent switch
/// was set to silent — the default `.soloAmbient` category is muted by that
/// switch. Reference counted because pager neighbours can each hold a
/// model, and the last one out must be the one that hands audio focus back
/// (`.notifyOthersOnDeactivation` resumes whatever was playing before).
///
/// The Mac has no audio session to claim: both calls do nothing there.
@MainActor
enum VideoAudioSession {
    private static var activations = 0

    static func activate() {
        activations += 1
        guard activations == 1 else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
        #endif
    }

    static func deactivate() {
        guard activations > 0 else { return }
        activations -= 1
        guard activations == 0 else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
        #endif
    }
}
