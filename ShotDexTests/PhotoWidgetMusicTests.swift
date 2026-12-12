import Foundation
import Testing
@testable import ShotDex

/// The photo widget's Music line (FS-08.04 §5e): what it says in each state,
/// which buttons it carries, when the widget looks at the player again, and
/// how the switch is stored. Pure, so none of it needs Apple Music, which the
/// simulator does not have.
struct PhotoWidgetMusicTests {

    // MARK: Settings (AC-52, AC-53, AC-54)

    @Test func aNewDesignHasNoMusicLine() {
        let settings = PhotoWidgetSettings()
        #expect(settings.showsMusic == false)
        #expect(!PhotoWidgetComponent.components(settings: settings).contains(.music))
    }

    @Test func theMusicSwitchSurvivesARoundTrip() throws {
        var settings = PhotoWidgetSettings()
        settings.showsMusic = true
        let decoded = try JSONDecoder().decode(
            PhotoWidgetSettings.self, from: JSONEncoder().encode(settings)
        )
        #expect(decoded.showsMusic)
    }

    @Test func aDesignSavedBeforeMusicStillDecodes() throws {
        var settings = PhotoWidgetSettings()
        settings.showsWeather = true
        settings.timeFormat = "HH:mm"
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any]
        )
        object.removeValue(forKey: "showsMusic")
        let decoded = try JSONDecoder().decode(
            PhotoWidgetSettings.self, from: JSONSerialization.data(withJSONObject: object)
        )
        #expect(decoded.showsMusic == false)
        #expect(decoded.showsWeather)
        #expect(decoded.timeFormat == "HH:mm")
    }

    @Test func theMusicLineIsAPieceLikeAnyOther() {
        var settings = PhotoWidgetSettings()
        settings.showsTime = true
        settings.showsMusic = true
        settings.showsCalendar = true
        let pieces = PhotoWidgetComponent.components(settings: settings)
        #expect(pieces.contains(.music))
        // Before the calendar, which takes whatever height is left.
        #expect(pieces.firstIndex(of: .music)! < pieces.firstIndex(of: .calendar)!)

        let corner = PhotoWidgetSettings.Anchor(x: 1, y: 1)
        settings.setAnchor(corner, for: .music, in: pieces)
        settings.setScale(1.3, for: .music)
        #expect(settings.anchor(for: .music) == corner)
        #expect(settings.componentScales["music"] == 1.3)
    }

    // MARK: What the line says (AC-56, AC-57)

    @Test func withoutAccessTheLineAsksAndHasNoButtons() {
        for access in [MusicNowPlaying.Access.denied, .notAsked] {
            let line = MusicNowPlaying(access: access).line(isCompact: false)
            #expect(line.title == "Music Access Needed")
            #expect(line.subtitle == "Tap to Allow")
            #expect(line.controls.isEmpty)
        }
    }

    @Test func nothingQueuedOffersPlay() {
        let line = MusicNowPlaying(access: .allowed).line(isCompact: false)
        #expect(line.title == "Not Playing")
        #expect(line.subtitle == "Apple Music")
        #expect(line.controls == [.playPause])
    }

    @Test func aSongWithNoNameIsAppleMusic() {
        let song = MusicNowPlaying(access: .allowed, hasItem: true, title: "  ", artist: nil, isPlaying: true)
        let line = song.line(isCompact: false)
        #expect(line.title == "Apple Music")
        #expect(line.subtitle == nil)
    }

    @Test func aSongShowsTitleArtistAndThreeButtons() {
        let line = MusicNowPlaying.sample.line(isCompact: false)
        #expect(line.title == "Golden Hour")
        #expect(line.subtitle == "Sample Song")
        #expect(line.controls == [.previous, .playPause, .next])
    }

    @Test func aSmallWidgetKeepsOnlyPlayPause() {
        #expect(MusicNowPlaying.sample.line(isCompact: true).controls == [.playPause])
    }

    @Test func playPauseShowsWhatATapWillDo() {
        #expect(MusicControl.playPause.symbolName(isPlaying: true) == "pause.fill")
        #expect(MusicControl.playPause.symbolName(isPlaying: false) == "play.fill")
        #expect(MusicControl.playPause.accessibilityLabel(isPlaying: true) == "Pause")
        #expect(MusicControl.next.accessibilityLabel(isPlaying: true) == "Next Track")
    }

    @Test func aLineAskingForAccessOpensWidgetSettings() {
        let link = WidgetDeepLink.widgetSettings
        #expect(link.url.absoluteString == "shotdex://widget-settings")
        #expect(WidgetDeepLink(url: link.url) == link)
    }

    // MARK: When to look again (AC-55)

    @Test func thePlayingSongEndsAtItsRemainingTime() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var song = MusicNowPlaying.sample
        song.duration = 200
        song.position = 150
        // 50 s left, plus the margin that lets the player move on first.
        #expect(song.songEnd(after: now) == now.addingTimeInterval(52))
    }

    @Test func songRedrawsWaitAtLeastFifteenMinutes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var short = MusicNowPlaying.sample
        short.duration = 200
        short.position = 150
        // 52 s to the end, but the reload budget keeps it to one per 15 min.
        #expect(short.reloadDate(after: now) == now.addingTimeInterval(15 * 60))
        var long = MusicNowPlaying.sample
        long.duration = 1_800
        long.position = 0
        #expect(long.reloadDate(after: now) == now.addingTimeInterval(1_802))
        var paused = short
        paused.isPlaying = false
        #expect(paused.reloadDate(after: now) == nil)
    }

    @Test func aPausedOrUnknownSongSetsNoReload() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var paused = MusicNowPlaying.sample
        paused.duration = 200
        paused.position = 150
        paused.isPlaying = false
        #expect(paused.songEnd(after: now) == nil)
        #expect(MusicNowPlaying(access: .allowed).songEnd(after: now) == nil)
        var finished = MusicNowPlaying.sample
        finished.duration = 200
        finished.position = 200
        #expect(finished.songEnd(after: now) == nil)
    }
}
