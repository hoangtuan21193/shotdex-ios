import SwiftUI

/// Everything a photo widget draws over its picture: the time, the date, a
/// month grid or today's events, and the weather — whichever of them the
/// user's settings turn on.
///
/// One view for all four widgets **and** for the live preview in Settings, so
/// what the user sets up is drawn by the code that draws the widget. A second
/// implementation for the preview is how a preview starts lying.
struct PhotoWidgetFace: View {
    let date: Date
    let settings: PhotoWidgetSettings
    /// Widget width in points; every size scales from it.
    let width: Double
    /// Widget height in points, when known — it decides how many event rows
    /// the list has room for (EX-02 §5b). Nil lists everything.
    var height: Double?
    var weather: WeatherSnapshot?
    var calendarSnapshot: CalendarSnapshot?
    /// Tall families get the grid and the event list; a small one has room for
    /// one of them.
    var isCompact = false
    /// Which pieces this instance draws. Nil means all of them, which is what
    /// a widget that has never been rearranged still does.
    var components: [PhotoWidgetComponent]?
    /// Set when the colour was worked out from the picture under *this* block
    /// — the Smart swatch. Nil means the user chose a fixed colour, and the
    /// hex in the settings is the answer.
    var textColor: Color?
    /// True for the face drawn for one line with its own style laid over the
    /// widget's — it must not look the style up a second time.
    var isLineFace = false
    /// The line's own Bold, when it has one. The widget's Bold means the
    /// headline, so a date that only overrides its colour stays regular.
    var lineIsBold = false
    /// Height the rest of the block uses, for a calendar line drawn by a
    /// face of its own: that face draws nothing else, so it must be told
    /// what the time, date and weather above it took.
    var heightAboveList: CGFloat = 0

    /// The song for the Music line, set where the face is drawn: the widget
    /// reads the player, the editor's preview passes a sample.
    @Environment(\.photoWidgetMusic) private var music
    /// True on the Home Screen, where the buttons drive the player. The
    /// editor's preview draws them but must not start the music.
    @Environment(\.photoWidgetMusicIsLive) private var isMusicLive

    private var resolvedColor: Color {
        textColor ?? WidgetTextColor.color(hex: settings.textColorHex)
    }

    private var headlineSize: CGFloat {
        settings.scaledHeadlineSize(forWidgetWidth: width) * settings.scale(for: .time)
    }
    private var supportingSize: CGFloat { settings.scaledSupportingSize(forWidgetWidth: width) }
    private func supportingSize(for component: PhotoWidgetComponent) -> CGFloat {
        supportingSize * settings.scale(for: component)
    }

    var body: some View {
        VStack(alignment: horizontalAlignment, spacing: 4) {
            if draws(.time) {
                line(.time) {
                    Text(PhotoWidgetFormat.timeString(for: date, settings: settings))
                        .font(font(size: headlineSize, isBold: settings.isBold))
                }
            }
            if draws(.date) {
                line(.date) {
                    Text(PhotoWidgetFormat.dateString(for: date, settings: settings))
                        // Only a line styled on its own is bold: the widget's
                        // Bold has always meant the headline.
                        .font(font(size: supportingSize(for: .date), isBold: lineIsBold))
                }
            }
            if draws(.weather) {
                line(.weather) { weatherRow }
            }
            if draws(.music) {
                line(.music) { musicRow }
            }
            if draws(.calendar) {
                line(.calendar) { calendarRows }
            }
            if isEmpty {
                // A widget with every row off would be an empty rectangle the
                // user cannot tell from a broken one.
                Text("ShotDex")
                    .font(font(size: supportingSize, isBold: false))
            }
        }
        .foregroundStyle(resolvedColor)
        .shadow(
            color: .black.opacity(settings.legibility == .shadow ? 0.55 : 0),
            radius: 4,
            y: 1
        )
        .minimumScaleFactor(0.5)
        .multilineTextAlignment(textAlignment)
    }

    /// One line, drawn in the widget's style — or, when the user gave that
    /// line a style of its own, by a face for that line alone with the style
    /// laid over (FS-08.04 §6b). Either way it reports its own frame.
    @ViewBuilder
    private func line<Content: View>(
        _ component: PhotoWidgetComponent,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if !isLineFace, settings.hasLineStyle(component) {
            let ownColor = settings.lineStyles[component.rawValue]?.textColorHex
            PhotoWidgetFace(
                date: date,
                settings: settings.resolved(for: component),
                width: width,
                height: height,
                weather: weather,
                calendarSnapshot: calendarSnapshot,
                isCompact: isCompact,
                components: [component],
                // A fixed colour of its own beats the Smart answer for the
                // block; a Smart one of its own takes the block's.
                textColor: ownColor.map { WidgetTextColor.isSmart(hex: $0) ? (textColor ?? .white) : WidgetTextColor.color(hex: $0) } ?? textColor,
                isLineFace: true,
                lineIsBold: settings.lineStyles[component.rawValue]?.isBold ?? false,
                heightAboveList: component == .calendar ? otherLinesHeight + heightAboveList : 0
            )
        } else {
            content().reportsComponentFrame(component)
        }
    }

    /// Whether this instance draws a given piece: the widget's own rules
    /// first, then the filter that lets one group be drawn on its own.
    private func draws(_ component: PhotoWidgetComponent) -> Bool {
        guard component.isOn(in: settings) else { return false }
        guard let components else { return true }
        return components.contains(component)
    }

    private var isEmpty: Bool {
        !PhotoWidgetComponent.allCases.contains(where: draws)
    }

    // MARK: Weather

    @ViewBuilder
    private var weatherRow: some View {
        if let weather, !weather.isStale(at: date) {
            VStack(alignment: horizontalAlignment, spacing: 1) {
                HStack(spacing: 6) {
                    Image(
                        systemName: WeatherFormat.symbolName(
                            code: weather.conditionCode, isNight: weather.isNight
                        )
                    )
                    .symbolRenderingMode(.hierarchical)
                    Text(
                        WeatherFormat.temperatureString(
                            celsius: weather.temperatureCelsius,
                            unit: settings.temperatureUnit
                        )
                    )
                    .font(font(size: weatherTemperatureSize, isBold: settings.isBold))
                    Text(WeatherFormat.conditionName(code: weather.conditionCode))
                        .font(font(size: supportingSize(for: .weather), isBold: false))
                        .lineLimit(1)
                }
                if settings.showsHighLow,
                   let highLow = WeatherFormat.highLowString(
                       highCelsius: weather.highCelsius,
                       lowCelsius: weather.lowCelsius,
                       unit: settings.temperatureUnit
                   ) {
                    Text(highLow)
                        .font(font(size: supportingSize(for: .weather) * 0.9, isBold: false))
                        .monospacedDigit()
                }
                if settings.showsWeatherPlace, let place = weather.placeName {
                    Text(place)
                        .font(font(size: supportingSize(for: .weather) * 0.9, isBold: false))
                        .lineLimit(1)
                        .opacity(0.9)
                }
                // WeatherKit's terms: data shown is attributed to Apple
                // Weather wherever it appears.
                Text(verbatim: "\u{F8FF} Weather")
                    .font(.system(size: max(8, supportingSize(for: .weather) * 0.7)))
                    .lineLimit(1)
                    .opacity(0.7)
                    .accessibilityLabel("Apple Weather")
            }
        } else {
            Text(weather == nil ? "Weather not set up" : "Weather out of date")
                .font(font(size: supportingSize(for: .weather), isBold: false))
                .opacity(0.9)
        }
    }

    /// The weather widget's own headline is the temperature, so it takes the
    /// headline size unless the clock is already using it.
    private var weatherTemperatureSize: CGFloat {
        settings.showsTime
            ? supportingSize(for: .weather) * 1.4
            : settings.scaledHeadlineSize(forWidgetWidth: width) * settings.scale(for: .weather)
    }

    // MARK: Music

    private var musicLine: MusicNowPlaying.Line {
        (music ?? MusicNowPlaying(access: .notAsked)).line(isCompact: isCompact)
    }

    @ViewBuilder
    private var musicRow: some View {
        let line = musicLine
        let size = supportingSize(for: .music)
        let words = VStack(alignment: .leading, spacing: 1) {
            Text(line.title)
                .font(font(size: size * 1.05, isBold: true))
                .lineLimit(1)
            if let subtitle = line.subtitle {
                Text(subtitle)
                    .font(font(size: size * 0.9, isBold: false))
                    .lineLimit(1)
                    .opacity(0.78)
            }
        }
        // One row: the song, then its buttons beside it. Buttons under the
        // words cost a whole line, and that line came out of the calendar.
        let row = HStack(spacing: Self.musicButtonGap) {
            words
            ForEach(line.controls, id: \.self) { musicButton($0, size: size) }
        }
        // On the Home Screen a line asking for access opens Settings by
        // itself, so the rest of the widget keeps its own tap (a picked
        // photo). Small widgets ignore links; their whole-widget tap does it.
        if isMusicLive, music.map({ $0.access != .allowed }) ?? false {
            Link(destination: WidgetDeepLink.widgetSettings.url) { row }
        } else {
            row
        }
    }

    /// A widget button's target. Smaller than an app's 44pt, as Apple's own
    /// widgets draw them, but big enough that Pause does not land on Next —
    /// a skipped song has no undo.
    static let musicButtonSide: CGFloat = 34
    private static let musicButtonGap: CGFloat = 4

    /// The Music line's height, for the calendar's budget: the words, or a
    /// button when one is taller.
    private var musicRowHeight: CGFloat {
        let line = musicLine
        let size = supportingSize(for: .music)
        var words = size * 1.05 * 1.2
        if line.subtitle != nil { words += size * 0.9 * 1.2 + 1 }
        return max(words, line.controls.isEmpty ? 0 : Self.musicButtonSide)
    }

    @ViewBuilder
    private func musicButton(_ control: MusicControl, size: CGFloat) -> some View {
        let isPlaying = music?.isPlaying ?? false
        let glyph = Image(systemName: control.symbolName(isPlaying: isPlaying))
            .font(.system(size: max(14, size * 1.2), weight: .semibold))
            .frame(width: Self.musicButtonSide, height: Self.musicButtonSide)
            .contentShape(Rectangle())
            .accessibilityLabel(control.accessibilityLabel(isPlaying: isPlaying))
        #if os(iOS)
        if isMusicLive {
            Button(intent: MusicControlIntent(control)) { glyph }
                .buttonStyle(.plain)
        } else {
            glyph
        }
        #else
        glyph
        #endif
    }

    // MARK: Calendar

    @ViewBuilder
    private var calendarRows: some View {
        if settings.calendarStyle.showsGrid {
            MonthGridView(
                date: date,
                settings: settings,
                size: supportingSize(for: .calendar),
                fontPostScriptName: settings.fontPostScriptName,
                accent: resolvedColor
            )
            .frame(maxWidth: gridWidth)
        } else {
            // An event line is cut, never shrunk: the face allows shrinking so
            // a long clock format still fits, but applying that to a list made
            // the titles a different size from the times beside them.
            eventRows
                .minimumScaleFactor(1)
        }
    }

    /// The grid is a table of digits, so it is sized by its content rather
    /// than stretched across a wide widget.
    private var gridWidth: CGFloat { min(rowWidth, 7 * (supportingSize(for: .calendar) * 1.9)) }

    /// Width available to a line of text: the face (already inside
    /// WidgetKit's content margins, in the widget and the preview alike) less
    /// the margin each piece keeps from it.
    private var rowWidth: CGFloat { max(40, width - PhotoWidgetArrangedFace<EmptyView>.inset * 2) }

    private var eventSize: CGFloat { supportingSize(for: .calendar) * 0.9 }

    /// One row of the list — a heading or an event — with its spacing.
    var eventLineHeight: CGFloat { eventSize * 1.3 + 2 }

    /// How many list rows fit under whatever else this block draws. Worked
    /// out from the widget's height rather than measured, because a widget is
    /// drawn once: there is no second pass in which to notice the overflow.
    var eventLines: Int {
        guard let height else { return .max }
        let used = PhotoWidgetArrangedFace<EmptyView>.inset * 2 + 12 + otherLinesHeight + heightAboveList
        // Three when they fit (a heading, one event and "+N more"); never
        // more rows than the widget has room for, and two at the least.
        let fit = Int((height - used) / eventLineHeight)
        // With the block's other lines to leave room for, what fits is all
        // there is — possibly nothing: a forced row would cover them.
        if heightAboveList > 0 { return max(0, fit) }
        return fit >= 3 ? fit : max(2, fit)
    }

    /// What the time, date, weather and music lines of this block take.
    var otherLinesHeight: CGFloat {
        var used: CGFloat = 0
        if draws(.time) { used += headlineSize * 1.2 + 4 }
        if draws(.date) { used += supportingSize(for: .date) * 1.3 + 4 }
        if draws(.weather) {
            used += weatherTemperatureSize * 1.25 + 4
            if settings.showsHighLow { used += supportingSize(for: .weather) * 1.2 }
            if settings.showsWeatherPlace { used += supportingSize(for: .weather) * 1.2 }
        }
        if draws(.music) {
            used += musicRowHeight + 4
        }
        return used
    }

    @ViewBuilder
    private var eventRows: some View {
        if let snapshot = calendarSnapshot, snapshot.hasAccess, snapshot.covers(date) {
            let sections = CalendarAgenda.sections(
                events: snapshot.events,
                at: date,
                days: settings.calendarDays,
                hiddenCalendarIds: settings.hiddenCalendarIds
            )
            if sections.isEmpty {
                eventNote(
                    settings.calendarDays == 1
                        ? String(localized: "Nothing left today")
                        : String(localized: "No events in the next \(settings.calendarDays) days")
                )
            } else if eventLines > 0 {
                // The most rows the widget could hold, then fewer: the first
                // that fits the height the layout offers is drawn. The layout
                // offers the real gap the other blocks leave (EX-02 §5b).
                let most = min(eventLines, sections.reduce(0) { $0 + 1 + $1.events.count })
                ViewThatFits(in: .vertical) {
                    ForEach(Array(stride(from: most, through: 1, by: -1)), id: \.self) { lines in
                        agendaList(CalendarAgenda.fit(sections, lines: lines))
                    }
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        } else if calendarSnapshot?.hasAccess == false {
            eventNote(String(localized: "Calendar access is off"))
        } else {
            // No read at all yet, or one too old to cover today: not the same
            // as being refused, and must not read like it.
            eventNote(String(localized: "Open ShotDex to read your calendar"))
        }
    }

    private func agendaList(_ fitted: CalendarAgenda.Fitted) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(fitted.sections) { section in
                if section.showsTitle {
                    Text(section.title)
                        .font(font(size: eventSize * 0.8, isBold: true))
                        .opacity(0.7)
                        .lineLimit(1)
                        .cappedWidth(rowWidth)
                }
                ForEach(section.events) { event in
                    eventRow(event)
                }
            }
            if fitted.remaining > 0 {
                Text("+\(fitted.remaining) more")
                    .font(font(size: eventSize * 0.95, isBold: false))
                    .opacity(0.85)
            }
        }
    }

    private func eventRow(_ event: CalendarSnapshot.Event) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(event.colorHex.map { WidgetTextColor.color(hex: $0) } ?? resolvedColor)
                .frame(width: 5, height: 5)
            Text(CalendarFormat.timeString(for: event))
                .font(font(size: eventSize, isBold: false))
                .monospacedDigit()
                .opacity(0.9)
                .fixedSize()
            // The title is the only part that may be cut, and it is cut rather
            // than allowed to widen the row: a long event name used to push
            // the whole line past both edges of the widget, taking the colour
            // dot off the left with it.
            Text(event.title)
                .font(font(size: eventSize, isBold: false))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        // As wide as the text, never wider than the widget: a fixed full
        // width made the list a block across the whole widget, which every
        // other line then had to be moved out of the way of.
        .cappedWidth(rowWidth)
    }

    private func eventNote(_ text: String) -> some View {
        Text(text)
            .font(font(size: eventSize, isBold: false))
            .opacity(0.9)
    }

    // MARK: Shared

    private func font(size: CGFloat, isBold: Bool) -> Font {
        .widgetClock(
            postScriptName: settings.fontPostScriptName,
            size: size,
            isBold: isBold,
            usesMonospacedDigits: settings.usesMonospacedDigits
        )
    }

    private var horizontalAlignment: HorizontalAlignment {
        if settings.anchor.isLeading { return .leading }
        if settings.anchor.isTrailing { return .trailing }
        return .center
    }

    private var textAlignment: TextAlignment {
        if settings.anchor.isLeading { return .leading }
        if settings.anchor.isTrailing { return .trailing }
        return .center
    }
}

/// The month, as a grid, with today ringed. Draws `MonthGrid.Layout`, which
/// does all of the arithmetic.
struct MonthGridView: View {
    let date: Date
    let settings: PhotoWidgetSettings
    let size: CGFloat
    let fontPostScriptName: String
    let accent: Color

    var body: some View {
        let layout = MonthGrid.layout(
            for: date,
            weekStartsOnMonday: settings.weekStartsOnMonday
        )
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(Array(layout.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.widgetClock(
                            postScriptName: fontPostScriptName,
                            size: size * 0.72,
                            isBold: false,
                            usesMonospacedDigits: true
                        ))
                        .opacity(0.75)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(weeks(of: layout).enumerated()), id: \.offset) { weekIndex, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { dayIndex, day in
                        let index = weekIndex * 7 + dayIndex
                        dayCell(day: day, isToday: index == layout.todayIndex)
                    }
                }
            }
        }
    }

    private func dayCell(day: Int?, isToday: Bool) -> some View {
        Text(day.map(String.init) ?? " ")
            .font(.widgetClock(
                postScriptName: fontPostScriptName,
                size: size * 0.82,
                isBold: isToday,
                usesMonospacedDigits: true
            ))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 1)
            .background {
                // Today is a filled pill in the text colour, with the day
                // number knocked out of it — legible over any photo, and the
                // only marker the grid needs.
                if isToday {
                    Capsule().fill(accent.opacity(0.9))
                }
            }
            .foregroundStyle(isToday ? Color.black : accent)
    }

    private func weeks(of layout: MonthGrid.Layout) -> [[Int?]] {
        stride(from: 0, to: layout.days.count, by: 7).map {
            Array(layout.days[$0..<min($0 + 7, layout.days.count)])
        }
    }
}

/// The gradient behind the text when a photo is too busy for a shadow. It
/// follows the text, so the dark end is always under it wherever it was
/// dragged.
struct PhotoWidgetScrim: View {
    let anchor: PhotoWidgetSettings.Anchor

    var body: some View {
        LinearGradient(
            colors: [.black.opacity(0.55), .black.opacity(0.0)],
            startPoint: start,
            endPoint: end
        )
    }

    /// Text in the top third darkens downward, text in the bottom third
    /// upward, and text in the middle gets an even wash — a gradient with both
    /// ends in the middle would be a flat black band.
    private var start: UnitPoint {
        if anchor.y < 0.34 { return .top }
        if anchor.y > 0.66 { return .bottom }
        return .center
    }

    private var end: UnitPoint {
        if anchor.y < 0.34 { return .center }
        if anchor.y > 0.66 { return .center }
        return .bottom
    }
}

extension PhotoWidgetSettings.Anchor {
    /// The alignment this anchor rounds to, for the stack that holds the text.
    /// The fine position is applied as an offset on top of it, so a block
    /// dragged near an edge stays inside the widget rather than hanging off it.
    var alignment: Alignment {
        let horizontal: HorizontalAlignment = isLeading ? .leading : (isTrailing ? .trailing : .center)
        let vertical: VerticalAlignment = y < 0.34 ? .top : (y > 0.66 ? .bottom : .center)
        return Alignment(horizontal: horizontal, vertical: vertical)
    }

    /// How far from that alignment the block actually sits, in points, given
    /// the space it is placed in and the size it takes up. Pure arithmetic, so
    /// the widget and the Settings preview cannot drift apart.
    func offset(in size: CGSize, contentSize: CGSize, inset: CGFloat) -> CGSize {
        let available = CGSize(
            width: max(0, size.width - contentSize.width - inset * 2),
            height: max(0, size.height - contentSize.height - inset * 2)
        )
        let targetX = available.width * x
        let targetY = available.height * y
        // The alignment already places the block at one of three stops; the
        // offset is the distance from that stop to where it was dragged.
        let stopX: CGFloat = isLeading ? 0 : (isTrailing ? available.width : available.width / 2)
        let stopY: CGFloat = y < 0.34 ? 0 : (y > 0.66 ? available.height : available.height / 2)
        return CGSize(width: targetX - stopX, height: targetY - stopY)
    }
}

/// The photo behind a widget, filled, zoomed and shifted the way the user
/// framed it in Settings.
///
/// Both processes draw it with this view: a photo that sits differently in the
/// preview than in the widget makes the preview a lie, and the whole point of
/// pinching it in Settings is to choose what the widget shows.
struct PhotoWidgetImageLayer: View {
    let image: Image
    let settings: PhotoWidgetSettings
    /// Width ÷ height of the picture. Needed because a filled photo is
    /// already cropped before any zoom: a 3:2 frame in a square widget hides a
    /// third of itself, and that hidden part is what a two-finger drag should
    /// be able to bring into view. Defaults to 1, which behaves as the old
    /// zoom-only maths did.
    var aspectRatio: Double = 1

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let scale = max(1, min(settings.photoScale, PhotoWidgetSettings.maximumPhotoScale))
            let slack = PhotoWidgetImageLayer.slack(
                in: size, aspectRatio: aspectRatio, scale: scale
            )
            image
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale)
                .offset(
                    x: slack.width * settings.photoOffsetX,
                    y: slack.height * settings.photoOffsetY
                )
                .frame(width: size.width, height: size.height)
                .clipped()
        }
    }

    /// How far the picture can move in each direction before an edge shows.
    ///
    /// Half the overflow: the part the fill already cropped, plus whatever the
    /// zoom added. Pure, so "can I still drag this at 1×" is a test.
    static func slack(in size: CGSize, aspectRatio: Double, scale: Double) -> CGSize {
        guard size.width > 0, size.height > 0, aspectRatio > 0 else { return .zero }
        let frameAspect = size.width / size.height
        // scaledToFill matches the short side, so the long side overflows.
        let filled: CGSize = aspectRatio > frameAspect
            ? CGSize(width: size.height * aspectRatio, height: size.height)
            : CGSize(width: size.width, height: size.width / aspectRatio)
        return CGSize(
            width: max(0, (filled.width * scale - size.width) / 2),
            height: max(0, (filled.height * scale - size.height) / 2)
        )
    }
}

/// Where each piece of the face ended up, so the editor can put a finger on
/// the exact line rather than on the stack it belongs to.
///
/// Selecting used to hit-test against the group, which meant tapping the date
/// selected the clock — the first piece in the stack — and there was no way to
/// reach anything below the first line at all.
struct PhotoWidgetComponentFrames: PreferenceKey {
    static let defaultValue: [PhotoWidgetComponent: CGRect] = [:]

    static func reduce(
        value: inout [PhotoWidgetComponent: CGRect],
        nextValue: () -> [PhotoWidgetComponent: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The coordinate space every reported frame is measured in.
enum PhotoWidgetFaceSpace {
    static let name = "photoWidgetFace"
}

extension View {
    func reportsComponentFrame(_ component: PhotoWidgetComponent) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: PhotoWidgetComponentFrames.self,
                    value: [component: proxy.frame(in: .named(PhotoWidgetFaceSpace.name))]
                )
            }
        }
    }
}

// MARK: Effects

/// Brightness and Blur over the photo (FS-08.04 §5d), drawn by both processes
/// with this one view so the preview cannot disagree with the widget.
///
/// The blur is SwiftUI's, applied at the widget's own pixel size: the cost is
/// one offscreen buffer the size of the widget, never a pass over the full
/// photo, which keeps the extension inside its memory ceiling without the app
/// having to write a second, pre-blurred copy of every frame.
struct PhotoWidgetEffectLayer: View {
    let image: Image?
    let settings: PhotoWidgetSettings
    var aspectRatio: Double = 1

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image, settings.photoBlur > 0 {
                    PhotoWidgetImageLayer(image: image, settings: settings, aspectRatio: aspectRatio)
                        .blur(
                            radius: PhotoWidgetEffects.blurRadius(settings.photoBlur, in: proxy.size),
                            opaque: true
                        )
                }
                PhotoWidgetEffects.wash(brightness: settings.photoBrightness)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .allowsHitTesting(false)
    }
}

enum PhotoWidgetEffects {
    /// The short side of a Small widget, the size Blur 100 = 20pt is set at.
    private static let smallShortSide: CGFloat = 170
    private static let maximumRadius: CGFloat = 20

    /// The same blur, in proportion, at every widget size.
    static func blurRadius(_ blur: Double, in size: CGSize) -> CGFloat {
        let shortSide = min(size.width, size.height)
        guard shortSide > 0 else { return 0 }
        return maximumRadius * CGFloat(min(max(blur, 0), 1)) * shortSide / smallShortSide
    }

    @ViewBuilder
    static func wash(brightness: Double) -> some View {
        if brightness < 0 {
            Color.black.opacity(-brightness)
        } else if brightness > 0 {
            Color.white.opacity(brightness)
        }
    }

    /// The patch drawn behind one line: its frame grown 8pt each way.
    static let patchOutset: CGFloat = 8
    static let patchCornerRadius: CGFloat = 12
    /// Half of the 12pt soft edge, as a Gaussian radius.
    static let patchFeather: CGFloat = 6
}

extension View {
    /// The face, with **Behind Text** effects drawn under each line.
    ///
    /// The line frames come from `PhotoWidgetComponentFrames`, read through a
    /// background preference rather than state, so the widget — which renders
    /// once and keeps no state — gets the same patches as the preview. All
    /// patches share one mask, so two lines dragged together merge into one
    /// patch instead of darkening twice where they overlap.
    ///
    /// `margins` is how far the face sits inside the widget (WidgetKit's
    /// content margins; zero in the preview), so the blurred photo under the
    /// patches lines up with the photo behind the whole widget.
    func photoWidgetBehindTextEffect(
        image: Image?,
        settings: PhotoWidgetSettings,
        aspectRatio: Double,
        size: CGSize,
        margins: EdgeInsets = EdgeInsets()
    ) -> some View {
        coordinateSpace(name: PhotoWidgetFaceSpace.name)
            .backgroundPreferenceValue(PhotoWidgetComponentFrames.self) { frames in
                if settings.effectArea == .behindText, !frames.isEmpty {
                    let full = CGSize(
                        width: size.width + margins.leading + margins.trailing,
                        height: size.height + margins.top + margins.bottom
                    )
                    PhotoWidgetEffectLayer(image: image, settings: settings, aspectRatio: aspectRatio)
                        .frame(width: full.width, height: full.height)
                        .mask {
                            ZStack(alignment: .topLeading) {
                                ForEach(Array(frames.values.enumerated()), id: \.offset) { _, rect in
                                    let patch = rect.insetBy(
                                        dx: -PhotoWidgetEffects.patchOutset,
                                        dy: -PhotoWidgetEffects.patchOutset
                                    )
                                    RoundedRectangle(
                                        cornerRadius: PhotoWidgetEffects.patchCornerRadius,
                                        style: .continuous
                                    )
                                    .frame(width: patch.width, height: patch.height)
                                    .offset(x: patch.minX + margins.leading, y: patch.minY + margins.top)
                                }
                            }
                            .frame(width: full.width, height: full.height, alignment: .topLeading)
                            .blur(radius: PhotoWidgetEffects.patchFeather)
                        }
                        .offset(x: -margins.leading, y: -margins.top)
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                }
            }
    }
}

extension EnvironmentValues {
    /// The song a photo widget face draws on its Music line (FS-08.04 §5e).
    @Entry var photoWidgetMusic: MusicNowPlaying?
    /// Whether the Music line's buttons drive the player — true only in the
    /// widget itself.
    @Entry var photoWidgetMusicIsLive = false
}

/// As wide as its content wants, but never wider than `limit` — and the
/// content is *offered* that limit, so a `lineLimit(1)` text inside is cut
/// with "…" instead of drawing past it. `frame(maxWidth:)` alone is greedy
/// (it takes the whole limit even for "Lunch"), and adding `fixedSize` to stop
/// that hands the text an unlimited width, so nothing is cut at all.
struct PhotoWidgetCappedWidth: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let width = min(subview.sizeThatFits(.unspecified).width, limit)
        return subview.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

extension View {
    func cappedWidth(_ limit: CGFloat) -> some View {
        PhotoWidgetCappedWidth(limit: limit) { self }
    }
}
