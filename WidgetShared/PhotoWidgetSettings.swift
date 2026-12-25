import Foundation

/// One saved look for the photo widget: a name, and everything that look sets.
///
/// This replaced four fixed widget kinds (Clock, Calendar, Weather, and one
/// that carried all three). They were never four widgets — they differed only
/// in which rows they started switched on, and the split actively took
/// something away, because a "Clock" could not be given the weather even
/// though the face draws it fine. A design can carry any of the rows, and a
/// user can keep as many designs as they have widgets.
///
/// The `id` is what a placed widget remembers, so renaming a design does not
/// orphan the widget showing it, and it is also the name of the folder that
/// design's rendered pictures live in.
struct PhotoWidgetDesign: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var settings: PhotoWidgetSettings

    init(id: String = UUID().uuidString, name: String, settings: PhotoWidgetSettings) {
        self.id = id
        self.name = name
        self.settings = settings
    }

    /// Folder inside the App Group holding this design's rendered pictures.
    var directoryName: String { PhotoWidgetDesign.directoryName(id: id) }

    static func directoryName(id: String) -> String { "photo-widget-\(id)" }

    /// What a design starts as: the time and the date over a photo. That is
    /// the widget people place most, and the weather and the calendar are one
    /// toggle away.
    static func makeDefault(name: String = "My Widget") -> PhotoWidgetDesign {
        PhotoWidgetDesign(name: name, settings: PhotoWidgetSettings())
    }
}

/// WidgetKit's `kind` for the one photo widget. A stable string — changing it
/// orphans every widget already placed.
enum PhotoWidgetIdentity {
    static let widgetKind = "ShotDexPhoto"
}

/// Everything the user chose for one of those widgets, in a file both
/// processes read. Written by Settings, read by the widget on every timeline
/// build.
///
/// It carries no photo of its own: the pictures live beside it as small JPEGs
/// (`PhotoWidgetSnapshot`), because the widget cannot reach the photo library
/// and a widget process must not decode a full-resolution image.
struct PhotoWidgetSettings: Codable, Equatable {
    /// Where the background picture comes from.
    enum Source: Codable, Equatable, Hashable {
        /// One photo the user picked.
        case photo(assetId: String)
        /// An album, shown one photo at a time.
        case album(collectionId: String, title: String)
        /// No picture — the widget on a plain background.
        case none
    }

    /// How often an album source moves to the next photo. Every period is
    /// counted from local midnight, so 15 minutes turns at :00 :15 :30 :45 and
    /// changing the choice does not make the photo jump mid-period.
    enum Rotation: String, Codable, CaseIterable, Identifiable {
        case every15Minutes
        case every30Minutes
        case hourly
        case every3Hours
        case every6Hours
        case daily
        case never

        var id: String { rawValue }

        var title: String {
            switch self {
            case .every15Minutes: "15 Minutes"
            case .every30Minutes: "30 Minutes"
            case .hourly: "1 Hour"
            case .every3Hours: "3 Hours"
            case .every6Hours: "6 Hours"
            case .daily: "Every Day"
            case .never: "Never"
            }
        }

        /// Length of one period in minutes; nil for `daily` (a calendar day,
        /// which is 23 or 25 hours twice a year) and `never`.
        var minutes: Int? {
            switch self {
            case .every15Minutes: 15
            case .every30Minutes: 30
            case .hourly: 60
            case .every3Hours: 180
            case .every6Hours: 360
            case .daily, .never: nil
            }
        }
    }

    /// The order an album's kept photos are shown in.
    enum PhotoOrder: String, Codable, CaseIterable, Identifiable {
        /// A shuffle fixed per design: every kept photo once before any repeats.
        case random
        /// Newest first, as the album is sorted.
        case inOrder

        var id: String { rawValue }

        var title: String {
            switch self {
            case .random: "Random"
            case .inOrder: "In Order"
            }
        }
    }

    /// Where the text sits on the photo, as a fraction of the widget: (0,0)
    /// is the top-left corner and (1,1) the bottom-right. A fraction rather
    /// than a corner because the user places it by dragging it, and what they
    /// drag it to is rarely one of five corners.
    struct Anchor: Codable, Equatable, Hashable {
        var x: Double
        var y: Double

        init(x: Double, y: Double) {
            self.x = x.clampedToUnit
            self.y = y.clampedToUnit
        }

        static let topLeading = Anchor(x: 0, y: 0)
        static let center = Anchor(x: 0.5, y: 0.5)
        static let bottomLeading = Anchor(x: 0, y: 1)
        static let bottom = Anchor(x: 0.5, y: 1)

        /// Which way the lines line up under each other. Text dragged to the
        /// left edge reads as a left-aligned block; in the middle it reads as
        /// a centred one.
        var isLeading: Bool { x < 0.34 }
        var isTrailing: Bool { x > 0.66 }
    }

    /// Where Brightness and Blur act: on the whole photo, or only in a soft
    /// patch behind each line of text (FS-08.04 §5d).
    enum EffectArea: String, Codable, CaseIterable, Identifiable {
        case wholePhoto
        case behindText

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wholePhoto: "Whole Photo"
            case .behindText: "Behind Text"
            }
        }
    }

    /// How the text is kept readable over a photo.
    enum Legibility: String, Codable, CaseIterable, Identifiable {
        /// Nothing behind the text.
        case none
        /// A soft drop shadow — enough on most photos, costs no contrast.
        case shadow
        /// A gradient scrim behind the text block, for busy photos.
        case scrim

        var id: String { rawValue }

        var title: String {
            switch self {
            case .none: "None"
            case .shadow: "Shadow"
            case .scrim: "Scrim"
            }
        }
    }

    /// What the calendar row shows.
    enum CalendarStyle: String, Codable, CaseIterable, Identifiable {
        /// The coming days' events from the user's own calendars, grouped by
        /// day — `calendarDays` says how many days.
        case events
        /// The month, as a grid, with today marked.
        case monthGrid

        var id: String { rawValue }

        var title: String {
            switch self {
            case .events: "Events"
            case .monthGrid: "Month"
            }
        }

        var showsGrid: Bool { self == .monthGrid }
        var showsEvents: Bool { self == .events }
    }

    enum TemperatureUnit: String, Codable, CaseIterable, Identifiable {
        case system
        case celsius
        case fahrenheit

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: "System"
            case .celsius: "Celsius"
            case .fahrenheit: "Fahrenheit"
            }
        }
    }

    var source: Source = .none
    var rotation: Rotation = .hourly
    var photoOrder: PhotoOrder = .random

    var showsTime = true
    var showsDate = true
    /// A `DateFormatter` pattern, or empty for `timeStyle = .short`. Seconds are
    /// rejected when it is stored: a widget is refreshed by the system at most
    /// once a minute, so a seconds field would read as a stopped clock.
    var timeFormat = ""
    /// A `DateFormatter` pattern, or empty for `dateStyle = .medium`.
    var dateFormat = ""

    /// Whether the design carries the weather at all. Before designs this was
    /// implied by the widget's kind, which is exactly the restriction designs
    /// remove: a clock could not be given the weather even though the face
    /// draws it perfectly well.
    var showsWeather = false
    /// Whether it carries the month grid or today's events at all.
    /// `calendarStyle` then says which of the two.
    var showsCalendar = false
    /// Whether it carries the Music line: Apple Music's song and its buttons
    /// (FS-08.04 §5e). Off until the user turns it on, which is also the only
    /// moment Media Library access is asked for.
    var showsMusic = false

    var calendarStyle: CalendarStyle = .events
    /// How many days the event list covers, today included — one of
    /// `calendarDayChoices`. How many rows it shows is the widget's height to
    /// decide, not a setting (EX-02 §5b).
    var calendarDays = 2
    /// Calendars the user unticked. Stored as the hidden set rather than the
    /// shown one, so a calendar added later shows up without a visit here.
    var hiddenCalendarIds: Set<String> = []
    /// Weekday the month grid starts on, or nil for the region's own.
    var weekStartsOnMonday = false

    var temperatureUnit: TemperatureUnit = .system
    /// Show the day's high and low under the current temperature.
    var showsHighLow = true
    /// Show the place the weather is for.
    var showsWeatherPlace = true

    /// PostScript name of the typeface, or empty for the system font.
    var fontPostScriptName = ""
    /// Shown in Settings; a PostScript name is not a name a person reads.
    var fontDisplayName = "System"
    /// Point size of the headline row at the medium family; the other families
    /// scale from it (`scaledHeadlineSize`).
    var timeSize: Double = 34
    /// Point size of the supporting rows.
    var dateSize: Double = 13
    /// `true` draws the headline in a heavier weight, for the system font only —
    /// a chosen face already carries its own weight.
    var isBold = false
    /// Digits keep one width, so the clock does not jitter as it ticks.
    var usesMonospacedDigits = true

    /// `#RRGGBB`. Stored as a string because the file is read by two targets
    /// and neither should have to agree on a colour type.
    var textColorHex = "#FFFFFF"
    /// Where the block of text sits, dragged by the user on the preview. Any
    /// piece without a position of its own sits here, which is what keeps a
    /// widget set up before the pieces could be separated looking the same.
    var anchor: Anchor = .bottomLeading
    /// Per-piece positions, keyed by `PhotoWidgetComponent.rawValue`. Pieces
    /// left out share `anchor` and stack together.
    var componentAnchors: [String: Anchor] = [:]
    /// Per-piece size, as a multiplier on the type sizes. The weather block
    /// and the calendar had no size of their own before this: the two sliders
    /// only reached the clock and the supporting lines.
    var componentScales: [String: Double] = [:]
    /// Per-line typeface, weight and colour, keyed by
    /// `PhotoWidgetComponent.rawValue`. A line left out follows the widget's
    /// own style; a line with an entry keeps it when the widget style changes.
    var lineStyles: [String: LineStyle] = [:]
    var legibility: Legibility = .none
    /// −0.6…+0.4 — a black (negative) or white (positive) wash over the
    /// photo, its opacity the magnitude. −0.1 is the old 10% dim.
    var photoBrightness: Double = -0.1
    /// 0…1 — 1 is a 20pt blur on a Small widget, scaled with the widget.
    var photoBlur: Double = 0
    var effectArea: EffectArea = .wholePhoto

    static let brightnessRange: ClosedRange<Double> = -0.6...0.4

    /// How bright the picture under the text is once Brightness has been laid
    /// over it: a black wash multiplies, a white one pulls towards 1. Blur
    /// leaves the average where it was, so it is not in here.
    static func luma(_ luma: Double, brightness: Double) -> Double {
        brightness < 0 ? luma * (1 + brightness) : luma + (1 - luma) * brightness
    }

    /// How far the photo is zoomed past filling the widget, and where the
    /// zoomed photo is held. The user sets both by pinching and dragging the
    /// preview, and the widget applies the same numbers — the picture behind
    /// the clock is the part of it they framed, not whatever the middle
    /// happened to be.
    var photoScale: Double = 1
    /// -1…1 of the overflow in each direction; 0 keeps the photo centred.
    var photoOffsetX: Double = 0
    var photoOffsetY: Double = 0

    /// The Home Screen answer this widget has already taken in.
    ///
    /// The menu out there cannot be cleared by the app, so without this a
    /// photo picked once would go on overriding every later change made in
    /// ShotDex. Recorded when the menu's answer is applied, and compared on
    /// every timeline build: an answer that has not changed is not applied
    /// again, which leaves the app free to be the newer word.
    var appliedIntentSignature: String?

    init() {}

    /// Decoded field by field, with every value falling back to its default.
    ///
    /// The synthesised decoder fails the whole file when one key is missing,
    /// which would mean a settings file written by an older build — or by the
    /// version that only had a clock — throwing away everything the user set
    /// up. A widget's settings are small and worth keeping.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) .flatMap { $0 } ?? fallback
        }
        let defaults = PhotoWidgetSettings()
        source = value(.source, defaults.source)
        rotation = value(.rotation, defaults.rotation)
        photoOrder = value(.photoOrder, defaults.photoOrder)
        showsTime = value(.showsTime, defaults.showsTime)
        showsDate = value(.showsDate, defaults.showsDate)
        showsWeather = value(.showsWeather, defaults.showsWeather)
        showsCalendar = value(.showsCalendar, defaults.showsCalendar)
        showsMusic = value(.showsMusic, defaults.showsMusic)
        timeFormat = value(.timeFormat, defaults.timeFormat)
        dateFormat = value(.dateFormat, defaults.dateFormat)
        calendarStyle = value(.calendarStyle, defaults.calendarStyle)
        calendarDays = PhotoWidgetSettings.nearestCalendarDays(value(.calendarDays, defaults.calendarDays))
        hiddenCalendarIds = value(.hiddenCalendarIds, defaults.hiddenCalendarIds)
        weekStartsOnMonday = value(.weekStartsOnMonday, defaults.weekStartsOnMonday)
        temperatureUnit = value(.temperatureUnit, defaults.temperatureUnit)
        showsHighLow = value(.showsHighLow, defaults.showsHighLow)
        showsWeatherPlace = value(.showsWeatherPlace, defaults.showsWeatherPlace)
        fontPostScriptName = value(.fontPostScriptName, defaults.fontPostScriptName)
        fontDisplayName = value(.fontDisplayName, defaults.fontDisplayName)
        timeSize = value(.timeSize, defaults.timeSize)
        dateSize = value(.dateSize, defaults.dateSize)
        isBold = value(.isBold, defaults.isBold)
        usesMonospacedDigits = value(.usesMonospacedDigits, defaults.usesMonospacedDigits)
        textColorHex = value(.textColorHex, defaults.textColorHex)
        anchor = value(.anchor, defaults.anchor)
        componentAnchors = value(.componentAnchors, defaults.componentAnchors)
        componentScales = value(.componentScales, defaults.componentScales)
        lineStyles = value(.lineStyles, defaults.lineStyles)
        legibility = value(.legibility, defaults.legibility)
        photoBrightness = min(max(value(.photoBrightness, defaults.photoBrightness), -0.6), 0.4)
        photoBlur = min(max(value(.photoBlur, defaults.photoBlur), 0), 1)
        effectArea = value(.effectArea, defaults.effectArea)
        appliedIntentSignature = try? container.decodeIfPresent(String.self, forKey: .appliedIntentSignature)
        photoScale = max(1, min(value(.photoScale, defaults.photoScale), PhotoWidgetSettings.maximumPhotoScale))
        photoOffsetX = value(.photoOffsetX, defaults.photoOffsetX).clampedToSigned
        photoOffsetY = value(.photoOffsetY, defaults.photoOffsetY).clampedToSigned

        // A file written before the text could be dragged named one of five
        // corners; that corner is where the drag starts from.
        if !container.contains(.anchor),
           let legacy = try? container.decodeIfPresent(String.self, forKey: .placement),
           let migrated = PhotoWidgetSettings.anchor(forLegacyPlacement: legacy) {
            anchor = migrated
        }
    }

    /// Written field by field, because `placement` is a key this type reads
    /// and never writes: it belongs to the version whose text sat in a corner.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        try container.encode(rotation, forKey: .rotation)
        try container.encode(photoOrder, forKey: .photoOrder)
        try container.encode(showsTime, forKey: .showsTime)
        try container.encode(showsDate, forKey: .showsDate)
        try container.encode(showsWeather, forKey: .showsWeather)
        try container.encode(showsCalendar, forKey: .showsCalendar)
        try container.encode(showsMusic, forKey: .showsMusic)
        try container.encode(timeFormat, forKey: .timeFormat)
        try container.encode(dateFormat, forKey: .dateFormat)
        try container.encode(calendarStyle, forKey: .calendarStyle)
        try container.encode(calendarDays, forKey: .calendarDays)
        try container.encode(hiddenCalendarIds, forKey: .hiddenCalendarIds)
        try container.encode(weekStartsOnMonday, forKey: .weekStartsOnMonday)
        try container.encode(temperatureUnit, forKey: .temperatureUnit)
        try container.encode(showsHighLow, forKey: .showsHighLow)
        try container.encode(showsWeatherPlace, forKey: .showsWeatherPlace)
        try container.encode(fontPostScriptName, forKey: .fontPostScriptName)
        try container.encode(fontDisplayName, forKey: .fontDisplayName)
        try container.encode(timeSize, forKey: .timeSize)
        try container.encode(dateSize, forKey: .dateSize)
        try container.encode(isBold, forKey: .isBold)
        try container.encode(usesMonospacedDigits, forKey: .usesMonospacedDigits)
        try container.encode(textColorHex, forKey: .textColorHex)
        try container.encode(anchor, forKey: .anchor)
        try container.encode(componentAnchors, forKey: .componentAnchors)
        try container.encode(componentScales, forKey: .componentScales)
        try container.encode(lineStyles, forKey: .lineStyles)
        try container.encode(legibility, forKey: .legibility)
        try container.encode(photoBrightness, forKey: .photoBrightness)
        try container.encode(photoBlur, forKey: .photoBlur)
        try container.encode(effectArea, forKey: .effectArea)
        try container.encode(photoScale, forKey: .photoScale)
        try container.encode(photoOffsetX, forKey: .photoOffsetX)
        try container.encode(photoOffsetY, forKey: .photoOffsetY)
        try container.encodeIfPresent(appliedIntentSignature, forKey: .appliedIntentSignature)
    }

    /// The keys, spelled out because one of them is only ever read: a file
    /// from the version whose text sat in a corner still carries `placement`,
    /// and that is what the first drag starts from.
    enum CodingKeys: String, CodingKey {
        case source, rotation, photoOrder, showsTime, showsDate, timeFormat, dateFormat
        case showsWeather, showsCalendar, showsMusic
        case calendarStyle, calendarDays, hiddenCalendarIds, weekStartsOnMonday
        case temperatureUnit, showsHighLow, showsWeatherPlace
        case fontPostScriptName, fontDisplayName, timeSize, dateSize
        case isBold, usesMonospacedDigits, textColorHex
        case anchor, componentAnchors, componentScales, lineStyles, legibility
        case photoBrightness, photoBlur, effectArea
        case photoScale, photoOffsetX, photoOffsetY
        case appliedIntentSignature
        case placement
    }

    /// How far a photo may be zoomed in the preview. Past this a widget-sized
    /// JPEG is being enlarged into mush.
    static let maximumPhotoScale: Double = 3

    static func anchor(forLegacyPlacement placement: String) -> Anchor? {
        switch placement {
        case "topLeading": Anchor(x: 0, y: 0)
        case "top": Anchor(x: 0.5, y: 0)
        case "center": .center
        case "bottom": .bottom
        case "bottomLeading": .bottomLeading
        default: nil
        }
    }

    /// Where one piece sits: its own position, or the shared one.
    func anchor(for component: PhotoWidgetComponent) -> Anchor {
        componentAnchors[component.rawValue] ?? anchor
    }

    /// Moves one piece. The first piece moved away from the shared position
    /// pins every other piece where it already was, so dragging the clock does
    /// not drag the date along behind it.
    mutating func setAnchor(_ newAnchor: Anchor, for component: PhotoWidgetComponent, in components: [PhotoWidgetComponent]) {
        for other in components where componentAnchors[other.rawValue] == nil {
            componentAnchors[other.rawValue] = anchor
        }
        componentAnchors[component.rawValue] = newAnchor
    }

    /// Back to one stack at the shared position, at the sizes the sliders set.
    mutating func resetComponentAnchors() {
        componentAnchors = [:]
        componentScales = [:]
    }

    /// How much bigger or smaller one piece is drawn than the type sizes say.
    func scale(for component: PhotoWidgetComponent) -> Double {
        min(max(componentScales[component.rawValue] ?? 1, Self.componentScaleRange.lowerBound),
            Self.componentScaleRange.upperBound)
    }

    mutating func setScale(_ scale: Double, for component: PhotoWidgetComponent) {
        let clamped = min(max(scale, Self.componentScaleRange.lowerBound),
                          Self.componentScaleRange.upperBound)
        // A piece at its natural size stores nothing, so "reset" is a delete
        // and the file does not fill with 1.0s.
        if abs(clamped - 1) < 0.01 {
            componentScales.removeValue(forKey: component.rawValue)
        } else {
            componentScales[component.rawValue] = clamped
        }
    }

    /// One line's own typeface, weight and colour. Each field is optional so
    /// a line can take, say, its own colour and keep the widget's typeface.
    struct LineStyle: Codable, Equatable {
        var fontPostScriptName: String?
        var fontDisplayName: String?
        var isBold: Bool?
        var textColorHex: String?

        var isEmpty: Bool {
            fontPostScriptName == nil && isBold == nil && textColorHex == nil
        }
    }

    /// The style one line is drawn in: the widget's own, with whatever that
    /// line overrides laid over it (FS-08.04 §6b). Pure, so "changing the
    /// widget style leaves an overridden line alone" is a test.
    func resolved(for component: PhotoWidgetComponent) -> PhotoWidgetSettings {
        guard let style = lineStyles[component.rawValue], !style.isEmpty else { return self }
        var line = self
        if let name = style.fontPostScriptName {
            line.fontPostScriptName = name
            line.fontDisplayName = style.fontDisplayName ?? line.fontDisplayName
        }
        if let bold = style.isBold { line.isBold = bold }
        if let hex = style.textColorHex { line.textColorHex = hex }
        line.lineStyles = [:]
        return line
    }

    /// True when `component` has a style of its own.
    func hasLineStyle(_ component: PhotoWidgetComponent) -> Bool {
        lineStyles[component.rawValue].map { !$0.isEmpty } ?? false
    }

    /// Changes one line's style, dropping the entry when nothing is left in
    /// it so the file does not fill with empty objects.
    mutating func updateLineStyle(_ component: PhotoWidgetComponent, _ change: (inout LineStyle) -> Void) {
        var style = lineStyles[component.rawValue] ?? LineStyle()
        change(&style)
        lineStyles[component.rawValue] = style.isEmpty ? nil : style
    }

    /// Half size to double. Past that a line either cannot be read or cannot
    /// fit in the widget it is on.
    static let componentScaleRange: ClosedRange<Double> = 0.5...2

    static let `default` = PhotoWidgetSettings()

    /// The four kinds this feature shipped as before designs, kept only so a
    /// file written by that version can be read once and turned into designs.
    /// Nothing outside `PhotoWidgetSettingsFile.migrated(from:)` should use it.
    enum LegacyKind: String, CaseIterable {
        case clock
        case calendar
        case weather
        case combined

        var title: String {
            switch self {
            case .clock: "Clock"
            case .calendar: "Calendar"
            case .weather: "Weather"
            case .combined: "Time, Date and Weather"
            }
        }

        var directoryName: String { "photo-widget-\(rawValue)" }

        /// What the kind used to imply, now that the two are stored flags.
        var showsWeather: Bool { self == .weather || self == .combined }
        var showsCalendar: Bool { self == .calendar || self == .combined }
    }

    /// The defaults the old kinds opened on, applied when their settings are
    /// turned into designs so a migrated design looks like what it replaced.
    static func `default`(for kind: LegacyKind) -> PhotoWidgetSettings {
        var settings = PhotoWidgetSettings()
        settings.showsWeather = kind.showsWeather
        settings.showsCalendar = kind.showsCalendar
        switch kind {
        case .clock:
            break
        case .calendar:
            settings.showsTime = false
            settings.showsDate = true
            settings.dateSize = 15
            settings.anchor = .bottom
        case .weather:
            settings.showsTime = false
            settings.showsDate = true
        case .combined:
            settings.timeSize = 30
            settings.calendarStyle = .events
            settings.calendarDays = 1
        }
        return settings
    }

    /// Sizes the pickers offer, and the bounds anything typed is clamped to.
    static let timeSizeRange: ClosedRange<Double> = 18...72
    static let dateSizeRange: ClosedRange<Double> = 9...28
    /// The day spans the Days menu offers (EX-02 §5b).
    static let calendarDayChoices = [1, 2, 3, 7]

    /// A stored day count that is not one of the choices — typed into the
    /// file by hand, or from a build that offered others — rounds up to the
    /// next choice, so nothing is shown short of what was asked for.
    static func nearestCalendarDays(_ days: Int) -> Int {
        calendarDayChoices.first { $0 >= days } ?? calendarDayChoices.last ?? 7
    }

    /// Point size for one widget family, relative to the medium one the user
    /// sized against. A small family is narrower, not a different design.
    func scaledHeadlineSize(forWidgetWidth width: Double) -> Double {
        guard width > 0 else { return timeSize }
        // 329 pt is the medium family's width on a 6.1" iPhone — the size the
        // preview in Settings shows, so what the user set is what they get
        // there and everything else is proportional to it.
        let scale = max(0.6, min(1.6, width / 329))
        return timeSize * scale
    }

    func scaledSupportingSize(forWidgetWidth width: Double) -> Double {
        guard width > 0 else { return dateSize }
        let scale = max(0.7, min(1.4, width / 329))
        return dateSize * scale
    }

    /// The album or photo this is showing, in words, for the Settings row.
    var sourceSummary: String {
        switch source {
        case .photo: "One photo"
        case .album(_, let title): title
        case .none: "No photo"
        }
    }
}

extension PhotoWidgetDesign {
    /// `name`, or "name 2", "name 3"… when it is taken.
    static func uniqueName(_ name: String, taken: Set<String>) -> String {
        guard taken.contains(name) else { return name }
        var index = 2
        while taken.contains("\(name) \(index)") { index += 1 }
        return "\(name) \(index)"
    }
}

/// Every design the user has made, in one file, in the order the Settings
/// list shows them.
///
/// An array rather than a dictionary: this is a list a person reorders and
/// renames, and a dictionary would have to carry the order alongside anyway.
/// One file rather than one per design, because a widget reading a file that a
/// half-finished write left behind is a class of bug worth not having twice.
struct PhotoWidgetSettingsFile: Codable, Equatable {
    var designs: [PhotoWidgetDesign]

    static let fileName = "photo-widgets.json"

    /// A file with nothing in it still has to answer a placed widget, so it
    /// answers with one default design.
    static var `default`: PhotoWidgetSettingsFile {
        PhotoWidgetSettingsFile(designs: [.makeDefault()])
    }

    /// The design a widget falls back to: the first one. A widget whose design
    /// was deleted, and one placed before it was ever configured, both land
    /// here rather than drawing nothing.
    var firstDesign: PhotoWidgetDesign { designs.first ?? .makeDefault() }

    func design(id: String?) -> PhotoWidgetDesign {
        guard let id, let match = designs.first(where: { $0.id == id }) else {
            return firstDesign
        }
        return match
    }

    subscript(id: String) -> PhotoWidgetSettings {
        get { design(id: id).settings }
        set {
            guard let index = designs.firstIndex(where: { $0.id == id }) else { return }
            designs[index].settings = newValue
        }
    }

    /// Reads the file, migrating an older one **and writing the result back**
    /// before returning it.
    ///
    /// Persisting the migration here is not tidiness, it is correctness: a
    /// design's `id` is a fresh UUID, so a migration that stayed in memory
    /// would mint different ids on every read. The store compares what it
    /// holds against what is on disk to pick up edits made in the Home
    /// Screen's menu, and two reads that never agree made that comparison
    /// always true — an observable change on every pass, an app that never
    /// went idle, and frames rendered into a folder named after an id that
    /// was already stale.
    static func read() -> PhotoWidgetSettingsFile {
        guard let container = WidgetSharedContainer.url else { return .default }
        let url = container.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else {
            let file = PhotoWidgetSettingsFile.default
            file.write()
            return file
        }
        if let file = try? JSONDecoder().decode(PhotoWidgetSettingsFile.self, from: data),
           !file.designs.isEmpty {
            return file
        }
        // A file from before designs, or one whose design list came back
        // empty: rebuild it rather than hand back defaults over the top of
        // settings the user spent time on.
        let file = migrated(from: data) ?? .default
        file.write()
        return file
    }

    static func settings(id: String?) -> PhotoWidgetSettings {
        read().design(id: id).settings
    }

    private enum CodingKeys: String, CodingKey { case designs }

    /// One design, or nil when it cannot be read.
    private struct ReadableDesign: Decodable {
        let design: PhotoWidgetDesign?
        init(from decoder: Decoder) { design = try? PhotoWidgetDesign(from: decoder) }
    }

    /// Both processes write this file: the app when its Settings change, and
    /// the widget when the Home Screen's menu says something new. Last writer
    /// wins, which is what "change it in either place" means.
    func write() {
        guard let container = WidgetSharedContainer.url else { return }
        try? WidgetSharedContainer.encode(
            self, to: container.appendingPathComponent(Self.fileName)
        )
    }

    // MARK: Migration

    /// The shape this file had while there were four fixed widget kinds.
    private struct LegacyFile: Decodable {
        var byKind: [String: PhotoWidgetSettings]
    }

    /// Turns a pre-designs file into designs.
    ///
    /// Only the kinds the user actually set a photo on become designs — the
    /// other three were defaults nobody chose, and carrying them in would
    /// hand someone four list rows they never made. Each keeps the name its
    /// kind had, so a widget that said "Weather" is still called Weather, and
    /// the weather and calendar flags the kind used to imply become stored.
    static func migrated(from data: Data) -> PhotoWidgetSettingsFile? {
        guard let legacy = try? JSONDecoder().decode(LegacyFile.self, from: data) else {
            return nil
        }
        var designs: [PhotoWidgetDesign] = []
        for kind in PhotoWidgetSettings.LegacyKind.allCases {
            guard var settings = legacy.byKind[kind.rawValue], settings.source != .none else {
                continue
            }
            settings.showsWeather = kind.showsWeather
            settings.showsCalendar = kind.showsCalendar
            designs.append(PhotoWidgetDesign(name: kind.title, settings: settings))
        }
        guard !designs.isEmpty else { return .default }
        return PhotoWidgetSettingsFile(designs: designs)
    }

    /// Folders the pre-designs version rendered into. Nothing reads them once
    /// the designs exist, and each design re-renders into its own.
    static var legacyDirectoryNames: [String] {
        PhotoWidgetSettings.LegacyKind.allCases.map(\.directoryName)
    }
}

extension PhotoWidgetSettingsFile {
    /// Design by design: one that cannot be read is left out, rather than
    /// failing the file and taking every other design with it.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        designs = try container.decode([ReadableDesign].self, forKey: .designs).compactMap(\.design)
    }
}

/// Renders the time and date rows. Pure and calendar-injectable, so the
/// formats are unit-tested rather than eyeballed in a screenshot.
enum PhotoWidgetFormat {
    /// Patterns offered in Settings, in the order they are listed. An empty
    /// pattern means "whatever this region calls short" — the right default,
    /// and the only entry that follows a 24-hour system setting.
    static let timePresets: [(title: String, pattern: String)] = [
        ("System", ""),
        ("9:41", "h:mm"),
        ("9:41 AM", "h:mm a"),
        ("09:41", "HH:mm"),
        ("9.41", "h.mm"),
    ]

    static let datePresets: [(title: String, pattern: String)] = [
        ("System", ""),
        ("Fri 19 Sep", "EEE d MMM"),
        ("Friday, 19 September", "EEEE, d MMMM"),
        ("19/09/2026", "dd/MM/yyyy"),
        ("Sep 19", "MMM d"),
        ("2026-09-19", "yyyy-MM-dd"),
    ]

    /// A pattern the widget can honour: no seconds, and nothing longer than a
    /// line. A widget's timeline is rebuilt once a minute at best, so a
    /// seconds field would sit frozen on a wrong value.
    static func sanitized(pattern: String) -> String {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("s"), !trimmed.contains("S") else {
            return String(trimmed.filter { $0 != "s" && $0 != "S" })
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(trimmed.prefix(40))
    }

    static func timeString(
        for date: Date,
        settings: PhotoWidgetSettings,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        let pattern = sanitized(pattern: settings.timeFormat)
        if pattern.isEmpty {
            formatter.timeStyle = .short
            formatter.dateStyle = .none
        } else {
            formatter.dateFormat = pattern
        }
        return formatter.string(from: date)
    }

    static func dateString(
        for date: Date,
        settings: PhotoWidgetSettings,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        let pattern = sanitized(pattern: settings.dateFormat)
        if pattern.isEmpty {
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
        } else {
            formatter.dateFormat = pattern
        }
        return formatter.string(from: date)
    }
}

/// The pictures written for one photo widget: one for a single-photo source,
/// several for an album.
struct PhotoWidgetSnapshot: Codable, Equatable {
    struct Frame: Codable, Equatable {
        var assetId: String
        var fileName: String
        /// True when only a small on-device copy could be had (the original is
        /// in iCloud and did not download), so the next refresh tries again.
        var isSoft: Bool?
    }

    var frames: [Frame]
    var generatedAt: Date
    /// Longest edge these frames were rendered at. Missing on anything written
    /// before the size went up, which is exactly what marks it for redoing.
    var renderedPixels: Int?
    /// Which renderer wrote them. A frame from an older renderer is redone
    /// even when its size is right — version 1 wrote the blurred preview.
    var rendererVersion: Int?
    /// The album or photo these frames are of. A widget's own folder is reused
    /// only while it still holds the source the settings name; otherwise the
    /// per-album or per-photo folder is the one to read.
    var sourceId: String?
    /// Where the walk through a big album has got to (`albumSelection`).
    var cursorAssetId: String?

    static let empty = PhotoWidgetSnapshot(frames: [], generatedAt: .distantPast)

    /// True when these frames are smaller, or older, than what is drawn today.
    func isBelow(pixels: Int, rendererVersion current: Int = 0) -> Bool {
        (renderedPixels ?? 0) < pixels || (rendererVersion ?? 0) < current
    }
    var hasSoftFrames: Bool { frames.contains { $0.isSoft == true } }
    static let fileName = "snapshot.json"
    /// How many album photos are kept on disk per widget: two days of hourly
    /// rotation, about 7 MB at the rendered size.
    static let maxFrames = 48
    /// How many of those one refresh may swap for photos not kept yet, so a
    /// big album is walked through over time without rewriting 48 files at once.
    static let maxNewFramesPerRefresh = 12

    static func directoryURL(named name: String, in container: URL) -> URL {
        container.appendingPathComponent(name, isDirectory: true)
    }

    static func directoryURL(for design: PhotoWidgetDesign, in container: URL) -> URL {
        directoryURL(named: design.directoryName, in: container)
    }

    /// Where an album's frames live when a widget was pointed at it from the
    /// Home Screen. Keyed by album rather than by widget, because two widgets
    /// can be set to the same album and neither should pay for the other's
    /// copy — and because the identifier is what the widget carries.
    ///
    /// PhotoKit identifiers hold slashes (`ABCD-1234/L0/040`), which are path
    /// separators, so everything outside letters, digits and dashes becomes a
    /// dash.
    static func albumDirectoryName(albumId: String) -> String {
        let slug = albumId.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" ? character : "-"
        }
        return "photo-widget-album-" + String(slug).prefix(80)
    }

    /// Where one chosen photo's frame lives. Same slug rule as an album's
    /// folder, and a different prefix so the two can never collide.
    static func assetDirectoryName(assetId: String) -> String {
        let slug = assetId.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" ? character : "-"
        }
        return "photo-widget-asset-" + String(slug).prefix(80)
    }

    /// True for a folder keyed by its album or photo — one any number of
    /// placed widgets may be reading, and which no design owns.
    static func isSharedDirectory(named name: String) -> Bool {
        name.hasPrefix("photo-widget-album-") || name.hasPrefix("photo-widget-asset-")
    }

    /// Written by a widget each time it draws from a shared folder. The file's
    /// date is the message: it is how the app tells a folder a placed widget still reads from one
    /// whose widget is gone. The app cannot ask WidgetKit, because the
    /// widget's intent type lives in the extension.
    static let usageFileName = "in-use"

    static func markInUse(directoryName: String) {
        guard isSharedDirectory(named: directoryName), let container = WidgetSharedContainer.url
        else { return }
        let directory = directoryURL(named: directoryName, in: container)
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try? Data().write(to: directory.appendingPathComponent(usageFileName), options: .atomic)
    }

    /// How long a shared folder outlives the last widget that read it. A
    /// placed widget rebuilds its timeline every couple of hours, so two weeks
    /// of silence is a widget that was removed.
    static let abandonedAfter: TimeInterval = 14 * 24 * 3600

    static func isAbandoned(lastUsed: Date, now: Date = .now) -> Bool {
        now.timeIntervalSince(lastUsed) > abandonedAfter
    }

    /// Longest edge, in pixels, a frame has to be decoded at to fill `target`
    /// points without being enlarged. A Small widget needs a third of what a
    /// Large one does, and the extension has about 30 MB for everything.
    static func decodePixels(
        image: CGSize, filling target: CGSize, scale: Double, zoom: Double = 1, cap: Double = 1_600
    ) -> Double {
        guard image.width > 0, image.height > 0, target.width > 0, target.height > 0 else { return cap }
        let ratio = max(target.width / image.width, target.height / image.height)
        let needed = max(image.width, image.height) * ratio * scale * max(1, zoom)
        return min(cap, needed.rounded(.up))
    }

    /// The leading dates that between them show at most `limit` pictures.
    ///
    /// Every entry of a timeline holds on to its picture until the timeline is
    /// handed over, so the number of *different* pictures is what decides the
    /// extension's memory. The widget is rebuilt at the first date left out.
    static func leadingDates(
        _ dates: [Date], showingAtMost limit: Int, frameIndex: (Date) -> Int?
    ) -> [Date] {
        var shown: Set<Int> = []
        for (position, date) in dates.enumerated() {
            guard let index = frameIndex(date) else { continue }
            shown.insert(index)
            if shown.count > limit { return Array(dates.prefix(position)) }
        }
        return dates
    }

    static func read(directoryName: String) -> PhotoWidgetSnapshot {
        guard let container = WidgetSharedContainer.url else { return .empty }
        return WidgetSharedContainer.decode(
            PhotoWidgetSnapshot.self,
            at: directoryURL(named: directoryName, in: container)
                .appendingPathComponent(fileName)
        ) ?? .empty
    }

    static func read(designId: String) -> PhotoWidgetSnapshot {
        read(directoryName: PhotoWidgetDesign.directoryName(id: designId))
    }

    /// Which frame is showing at `date`. Pure, so the rotation is tested
    /// rather than watched for an hour. `seed` fixes the shuffle for `.random`:
    /// the same seed gives the same sequence on every call and in every widget.
    static func frameIndex(
        at date: Date,
        count: Int,
        rotation: PhotoWidgetSettings.Rotation,
        order: PhotoWidgetSettings.PhotoOrder = .inOrder,
        seed: String = "",
        calendar: Calendar = .current
    ) -> Int? {
        guard count > 0 else { return nil }
        guard let period = periodIndex(at: date, rotation: rotation, calendar: calendar) else { return 0 }
        let position = ((period % count) + count) % count
        switch order {
        case .inOrder:
            return position
        case .random:
            let cycle = period >= 0 ? period / count : (period - count + 1) / count
            return shuffled(count: count, seed: seed, cycle: cycle)[position]
        }
    }

    /// Which period `date` falls in, counted in whole periods since the era
    /// began and restarted at every local midnight. Nil for `.never`.
    static func periodIndex(
        at date: Date,
        rotation: PhotoWidgetSettings.Rotation,
        calendar: Calendar = .current
    ) -> Int? {
        guard rotation != .never else { return nil }
        // Whole local days since a fixed midnight. Not `ordinality(of: .day,
        // in: .era)`: that turns the day over at midnight UTC, which is 7 a.m.
        // in Vietnam, so "every day" changed photo over breakfast.
        let midnight = calendar.startOfDay(for: date)
        let reference = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let day = calendar.dateComponents([.day], from: reference, to: midnight).day ?? 0
        guard let minutes = rotation.minutes else { return day }
        let perDay = (24 * 60) / minutes
        let sinceMidnight = date.timeIntervalSince(midnight)
        let slot = min(perDay - 1, max(0, Int(sinceMidnight / 60) / minutes))
        return day * perDay + slot
    }

    /// A permutation of `0..<count` fixed by `seed` and `cycle`. A fresh
    /// shuffle each pass through the album, and the same one for anyone who
    /// asks with the same seed — FNV-1a for the string, SplitMix64 for the
    /// draws, because `Hasher` is salted per launch.
    static func shuffled(count: Int, seed: String, cycle: Int) -> [Int] {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        var state = hash ^ UInt64(bitPattern: Int64(cycle)) &* 0x9e37_79b9_7f4a_7c15
        func next() -> UInt64 {
            state = state &+ 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
        var result = Array(0..<count)
        guard count > 1 else { return result }
        for index in stride(from: count - 1, to: 0, by: -1) {
            let other = Int(next() % UInt64(index + 1))
            result.swapAt(index, other)
        }
        return result
    }

    /// The album photos one refresh keeps, and where the walk through the
    /// album has got to.
    struct AlbumSelection: Equatable {
        /// In album order (newest first), which is the order frames are written.
        var assetIds: [String]
        /// The last photo the walk brought in; the next refresh carries on
        /// just after it, wrapping round to the newest.
        var cursor: String?
    }

    /// Which album photos to keep after one refresh. Pure, so it is tested on
    /// lists of strings rather than on a photo library.
    ///
    /// - Photos still in the album stay; deleted ones drop out.
    /// - Photos added since the last refresh (`recent`) come in first.
    /// - Then the walk carries on from `cursor` round the album. While there is
    ///   room it fills it; once the cap is reached it swaps at most `maxNew`,
    ///   dropping the kept photos the walk passed longest ago — so a big album
    ///   is shown in full over time and no refresh rewrites 48 files.
    static func albumSelection(
        kept: [String],
        album: [String],
        cursor: String?,
        recent: Set<String> = [],
        cap: Int = maxFrames,
        maxNew: Int = maxNewFramesPerRefresh
    ) -> AlbumSelection {
        let count = album.count
        guard count > 0, cap > 0 else { return AlbumSelection(assetIds: [], cursor: nil) }
        let position = Dictionary(album.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let start = cursor.flatMap { position[$0] }.map { $0 + 1 } ?? 0
        /// Steps from the walk's next stop round to `index`: small means the
        /// walk is about to reach it again, so it was passed longest ago.
        func lap(_ index: Int) -> Int { ((index - start) % count + count) % count }

        var keep = Set(kept.filter { position[$0] != nil })
        let walk = (0..<count).map { album[(start + $0) % count] }
        let candidates = album.filter { recent.contains($0) && !keep.contains($0) }
            + walk.filter { !recent.contains($0) && !keep.contains($0) }
        let free = max(0, cap - keep.count)
        let taking = min(candidates.count, free > 0 ? free : maxNew)
        let newcomers = Array(candidates.prefix(taking))
        var newCursor = cursor.flatMap { position[$0] != nil ? $0 : nil }
        if let lastWalked = newcomers.last(where: { !recent.contains($0) }) { newCursor = lastWalked }

        let overflow = keep.count + newcomers.count - cap
        if overflow > 0 {
            let oldest = keep.sorted { lap(position[$0]!) < lap(position[$1]!) }.prefix(overflow)
            keep.subtract(oldest)
        }
        keep.formUnion(newcomers)
        return AlbumSelection(assetIds: album.filter { keep.contains($0) }, cursor: newCursor)
    }

    /// The album's photo list as of the last refresh, kept next to the frames
    /// so the next refresh can tell which photos were put in the album since.
    /// The app reads and writes it; the widget never opens it.
    static let seenFileName = "seen-assets.txt"

    /// The photos added to an album since the last refresh: every one in the
    /// album now that was not in it then. Capture date cannot answer this — an
    /// old photo dropped into the album today is new to it — and PhotoKit
    /// does not say when a photo joined an album, so the answer is a diff.
    /// With no earlier list (first refresh, or another album before) nothing
    /// counts as new, so a fresh album is walked from its newest photo.
    static func recentlyAdded(album: [String], seen: Set<String>?) -> Set<String> {
        guard let seen else { return [] }
        return Set(album.filter { !seen.contains($0) })
    }

    func imageURL(at index: Int, directoryName: String) -> URL? {
        guard frames.indices.contains(index), let container = WidgetSharedContainer.url
        else { return nil }
        return Self.directoryURL(named: directoryName, in: container)
            .appendingPathComponent(frames[index].fileName)
    }

    func imageURL(at index: Int, designId: String) -> URL? {
        imageURL(at: index, directoryName: PhotoWidgetDesign.directoryName(id: designId))
    }
}

private extension Double {
    /// 0…1, for the fractions that say where something sits.
    var clampedToUnit: Double { min(max(self, 0), 1) }
    /// -1…1, for the ones that say how far it is pushed either way.
    var clampedToSigned: Double { min(max(self, -1), 1) }
}
