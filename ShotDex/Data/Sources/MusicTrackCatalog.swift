import Foundation

/// One song that ships with the app (FS-12.19 §6). Not to be confused with
/// `MusicTrack`, the bed a project actually places.
struct BundledMusicTrack: Identifiable, Equatable, Hashable, Sendable {
    enum Mood: Sendable {
        case calm, upbeat, cinematic

        var title: String {
            switch self {
            case .calm: String(localized: "Calm", comment: "Bundled song mood, under its name in the Quick Video Music menu")
            case .upbeat: String(localized: "Upbeat", comment: "Bundled song mood, under its name in the Quick Video Music menu")
            case .cinematic: String(localized: "Cinematic", comment: "Bundled song mood, under its name in the Quick Video Music menu")
            }
        }
    }

    let id: String
    let displayName: String
    let artist: String
    let mood: Mood
    /// The line the licence asks for, word for word (CC BY 4.0).
    let credit: String
    /// The author's page for the track.
    let sourceURL: URL

    /// nil when the file is missing from the bundle (a test host).
    var url: URL? { Bundle.main.url(forResource: id, withExtension: "m4a") }
}

/// The songs in `Resources/Music` — their licences and sources are in
/// `Resources/Music/CREDITS.md`, which must change with this list.
enum MusicTrackCatalog {
    static let availableTracks: [BundledMusicTrack] = [
        kevin("dreamer", "Dreamer", .calm, "USUAN1600043"),
        kevin("dream-culture", "Dream Culture", .calm, "USUAN1300046"),
        kevin("montauk-point", "Montauk Point", .upbeat, "USUAN1400013"),
        kevin("brightly-fancy", "Brightly Fancy", .upbeat, "USUAN1100883"),
        BundledMusicTrack(
            id: "born-of-the-sky",
            displayName: "Born Of The Sky",
            artist: "Scott Buckley",
            mood: .cinematic,
            credit: "'Born Of The Sky' by Scott Buckley - released under CC-BY 4.0. www.scottbuckley.com.au",
            sourceURL: URL(string: "https://www.scottbuckley.com.au/library/born-of-the-sky/")!
        ),
        kevin("americana", "Americana", .cinematic, "USUAN1200092"),
    ]

    static func track(id: String) -> BundledMusicTrack? {
        availableTracks.first { $0.id == id }
    }

    /// The chosen song, then the others in catalog order after it: what a
    /// video longer than one song plays next (FS-12.19 §4).
    static func chain(startingWith id: String) -> [BundledMusicTrack] {
        guard let index = availableTracks.firstIndex(where: { $0.id == id }) else { return [] }
        return Array(availableTracks[index...] + availableTracks[..<index])
    }

    private static func kevin(_ id: String, _ title: String, _ mood: BundledMusicTrack.Mood, _ isrc: String) -> BundledMusicTrack {
        BundledMusicTrack(
            id: id,
            displayName: title,
            artist: "Kevin MacLeod",
            mood: mood,
            credit: "\"\(title)\" Kevin MacLeod (incompetech.com) / Licensed under Creative Commons: By Attribution 4.0 / https://creativecommons.org/licenses/by/4.0/",
            sourceURL: URL(string: "https://incompetech.com/music/royalty-free/index.html?isrc=\(isrc)")!
        )
    }
}
