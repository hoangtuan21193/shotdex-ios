import Foundation

/// What a widget can be made of, as New Widget offers it (FS-08.04 §2b).
///
/// The five lines plus the photo behind them. `PhotoWidgetComponent` is only
/// the lines — the pieces that can be dragged about — so the photo needs a
/// name of its own here.
enum PhotoWidgetPart: String, CaseIterable, Identifiable, Sendable {
    case photo, time, date, calendar, weather, music

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo: String(localized: "Photo", comment: "New Widget: a part a widget can show")
        case .time: String(localized: "Time", comment: "New Widget: a part a widget can show")
        case .date: String(localized: "Date", comment: "New Widget: a part a widget can show")
        case .calendar: String(localized: "Calendar", comment: "New Widget: a part a widget can show")
        case .weather: String(localized: "Weather", comment: "New Widget: a part a widget can show")
        case .music: String(localized: "Music", comment: "New Widget: a part a widget can show")
        }
    }

    func isOn(in settings: PhotoWidgetSettings) -> Bool {
        switch self {
        case .photo: settings.source != .none
        case .time: settings.showsTime
        case .date: settings.showsDate
        case .calendar: settings.showsCalendar
        case .weather: settings.showsWeather
        case .music: settings.showsMusic
        }
    }

    /// The parts a widget has, in the order New Widget lists them.
    static func parts(of settings: PhotoWidgetSettings) -> [PhotoWidgetPart] {
        allCases.filter { $0.isOn(in: settings) }
    }
}

extension PhotoWidgetSettings {
    /// Settings showing exactly `parts` and nothing else. The photo itself is
    /// chosen afterwards, in the editor, so it is not set here.
    ///
    /// The event list takes the room the other lines leave, and those sit at
    /// the bottom left, where a new widget has always put its text. One line
    /// leaves the top free; two or more fill a Medium widget's height, so the
    /// list goes beside them.
    init(parts: Set<PhotoWidgetPart>) {
        self.init()
        showsTime = parts.contains(.time)
        showsDate = parts.contains(.date)
        showsCalendar = parts.contains(.calendar)
        showsWeather = parts.contains(.weather)
        showsMusic = parts.contains(.music)
        guard showsCalendar else { return }
        let lines = PhotoWidgetComponent.components(settings: self)
        let top = Anchor(x: lines.count > 2 ? 1 : 0, y: 0)
        if lines.count == 1 {
            anchor = top
        } else {
            setAnchor(top, for: .calendar, in: lines)
        }
    }
}

extension PhotoWidgetDesign {
    /// A new widget of exactly these parts, named after them.
    static func make(parts: Set<PhotoWidgetPart>, taken: Set<String> = []) -> PhotoWidgetDesign {
        PhotoWidgetDesign(
            name: uniqueName(suggestedName(for: parts), taken: taken),
            settings: PhotoWidgetSettings(parts: parts)
        )
    }

    /// "Calendar", "Calendar and Music"; three or more is "My Widget", because
    /// a list of parts is what the row's second line is for.
    static func suggestedName(for parts: Set<PhotoWidgetPart>) -> String {
        let titles = PhotoWidgetPart.allCases.filter(parts.contains).map(\.title)
        switch titles.count {
        case 1: return titles[0]
        case 2: return String(localized: "\(titles[0]) and \(titles[1])", comment: "Name given to a new widget that shows two parts, such as Calendar and Music")
        default: return String(localized: "My Widget", comment: "Name given to a new widget that shows three or more parts")
        }
    }

    /// "Photo · Time · Date", or nil when it would only repeat the name.
    var partsSummary: String? {
        let titles = PhotoWidgetPart.parts(of: settings).map(\.title)
        guard !titles.isEmpty else {
            return String(localized: "Nothing chosen yet", comment: "Widget list: a saved widget that shows no photo and no lines")
        }
        let summary = titles.joined(separator: " · ")
        return summary == name ? nil : summary
    }
}

/// The small picture of a saved widget that Edit Widget shows beside its name.
/// The app draws it; the menu runs in the widget's process and only reads it.
enum PhotoWidgetThumbnail {
    static let directoryName = "widget-thumbnails"

    static func url(id: String, in container: URL) -> URL {
        container
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent("\(id).jpg")
    }

    static func data(id: String) -> Data? {
        WidgetSharedContainer.url.flatMap { try? Data(contentsOf: url(id: id, in: $0)) }
    }
}
