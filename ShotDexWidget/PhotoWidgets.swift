import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

/// The one widget that draws over a photo the user chose.
///
/// Which saved widget it shows is answered in the Home Screen's own Edit
/// Widget menu, so two of them can sit side by side looking nothing alike. The
/// settings file says what each one draws, and everything it draws — the
/// picture, the events, the weather — was written into the App Group by the
/// app — except the events, which the extension reads from EventKit itself
/// under the app's permission (EX-02 §5, v3). No PhotoKit, no network, no
/// location.
struct PhotoWidgetEntry: TimelineEntry {
    let date: Date
    /// The design this placed widget wears, so the view can name it when
    /// there is nothing else to show.
    let designName: String
    let settings: PhotoWidgetSettings
    let image: Image?
    let weather: WeatherSnapshot?
    let calendarSnapshot: CalendarSnapshot?
    /// The album (or "Photo") whose pictures the app has not copied yet.
    var pendingTitle: String?
    /// Width ÷ height of the picture, so a two-finger drag can reach the part
    /// the fill cropped away.
    var imageAspectRatio: Double = 1
    /// How bright that picture is, cell by cell. Measured once when it is
    /// decoded and carried with it, because the Smart colour asks a different
    /// question of it for every block of text.
    var lumaGrid: PhotoWidgetLumaGrid?
    /// Apple Music's song for the Music line, read when the timeline is built
    /// (FS-08.04 §5e). Nil when the design has no Music line.
    var music: MusicNowPlaying?
}

struct PhotoWidgetProvider: AppIntentTimelineProvider {
    /// One entry a minute for an hour when a clock is on show. A widget cannot
    /// redraw on its own, and `Text(date, style: .time)` — the free live clock
    /// — cannot honour a custom format, which is the point of these widgets.
    /// It is also why a seconds field is rejected when the format is stored.
    private static let clockEntries = 60
    /// Without a clock, the face only changes with the data behind it, so it
    /// steps every quarter of an hour instead.
    private static let quietEntries = 8
    private static let quietStep = 15
    /// How long a widget listing events goes before reading them again.
    private static let calendarReloadMinutes = 30
    /// How many different photos one timeline may hold. Its entries keep their
    /// pictures until it is handed over, so eight quarter-hour photos were
    /// eight decoded frames at once.
    private static let maximumPhotos = 3

    func placeholder(in context: Context) -> PhotoWidgetEntry {
        PhotoWidgetEntry(
            date: .now,
            designName: "",
            settings: PhotoWidgetSettings(),
            image: nil,
            weather: nil,
            calendarSnapshot: nil
        )
    }

    func snapshot(
        for configuration: ConfigurePhotoWidgetIntent,
        in context: Context
    ) async -> PhotoWidgetEntry {
        let payload = Payload()
        var entry = entry(for: .now, configuration: configuration, payload: payload, slot: PhotoSlot(context))
        if entry.settings.showsMusic { entry.music = await MusicNowPlayingReader.read() }
        return entry
    }

    func timeline(
        for configuration: ConfigurePhotoWidgetIntent,
        in context: Context
    ) async -> Timeline<PhotoWidgetEntry> {
        let calendar = Calendar.current
        let start = calendar.date(bySetting: .second, value: 0, of: .now) ?? .now
        // One pass over the files for the whole timeline, and one decode per
        // distinct picture in it. Reading them per entry would decode the same
        // JPEG sixty times to draw sixty different minutes of the same photo.
        let payload = Payload()
        let prepared = payload.design(for: configuration)
        let settings = prepared.settings

        let showsClock = settings.showsTime
        let count = showsClock ? Self.clockEntries : Self.quietEntries
        let step = showsClock ? 1 : Self.quietStep
        let listsEvents = settings.showsCalendar && settings.calendarStyle.showsEvents

        var dates = (0..<count).compactMap {
            calendar.date(byAdding: .minute, value: $0 * step, to: start)
        }
        let end = dates.last ?? start
        // A finished meeting leaves the list, and a new day's heading arrives,
        // at the moment it happens rather than at the next reload (AC-37).
        if listsEvents, let snapshot = payload.calendarSnapshot {
            dates += CalendarAgenda.changeDates(
                events: snapshot.events, after: start, until: end, calendar: calendar
            )
            dates = Array(Set(dates)).sorted()
        }
        let slot = PhotoSlot(context)
        var firstDateLeftOut: Date?
        if slot != nil {
            let frameCount = payload.snapshot(of: prepared).frames.count
            let drawn = PhotoWidgetSnapshot.leadingDates(dates, showingAtMost: Self.maximumPhotos) {
                PhotoWidgetSnapshot.frameIndex(
                    at: $0, count: frameCount, rotation: settings.rotation,
                    order: settings.photoOrder, seed: prepared.directoryName
                )
            }
            if drawn.count < dates.count { firstDateLeftOut = dates[drawn.count] }
            dates = drawn
        }
        // Read once for the whole timeline: the song does not change with the
        // minute, and the player only answers on the main actor.
        let music = settings.showsMusic ? await MusicNowPlayingReader.read() : nil
        let entries = dates.map {
            var entry = entry(for: $0, configuration: configuration, payload: payload, slot: slot, prepared: prepared)
            entry.music = music
            return entry
        }
        // A widget waiting on the app checks back sooner: the pictures arrive
        // the moment ShotDex is next opened, and the app reloads it then, but
        // this keeps a missed reload from lasting an hour. A widget listing
        // events reads them again within 30 minutes — the longest an event
        // added in Calendar waits to appear (EX-02 §5).
        let soon = calendar.date(byAdding: .minute, value: Self.calendarReloadMinutes, to: start) ?? end
        var next = listsEvents ? min(soon, end) : end
        if let firstDateLeftOut { next = min(next, firstDateLeftOut) }
        // The next song arrives when this one ends, not at the next quarter
        // hour (FS-08.04 §5e, AC-55).
        if let reload = music?.reloadDate(after: .now) { next = min(next, reload) }
        if payload.pendingTitle(for: prepared) != nil {
            next = min(next, calendar.date(byAdding: .minute, value: 15, to: start) ?? end)
        }
        let policy: TimelineReloadPolicy = .after(next)
        return Timeline(entries: entries, policy: policy)
    }

    /// Everything read off disk once per timeline build, with the pictures
    /// decoded lazily and kept.
    private final class Payload {
        let file = PhotoWidgetSettingsFile.read()
        let weather = WeatherSnapshot.read()
        /// Read here, under the app's calendar permission, so an event added
        /// in Calendar shows without ShotDex being opened (EX-02 §5, AC-36).
        /// The app's file is the fallback for a read that is refused. Lazy:
        /// a design that lists no events never touches EventKit.
        lazy var calendarSnapshot: CalendarSnapshot? = CalendarEventReader.isAuthorized
            ? CalendarEventReader.snapshot()
            : CalendarSnapshot.read()
        private var images: [String: LoadedImage] = [:]
        private var snapshots: [String: PhotoWidgetSnapshot] = [:]

        /// The saved widget this one shows. One placed before it was ever
        /// configured, or whose choice was deleted, shows the first.
        func design(for configuration: ConfigurePhotoWidgetIntent) -> PhotoWidgetDesign {
            file.design(id: configuration.design?.id)
        }

        /// The frames copied for this widget, if they are of the photo or
        /// album it names now.
        func snapshot(of design: PhotoWidgetDesign) -> PhotoWidgetSnapshot {
            if let cached = snapshots[design.id] { return cached }
            let snapshot = PhotoWidgetSnapshot.read(designId: design.id).matching(design.settings.source)
            snapshots[design.id] = snapshot
            return snapshot
        }

        /// What the app still has to copy, in words. Nil when nothing.
        func pendingTitle(for design: PhotoWidgetDesign) -> String? {
            guard snapshot(of: design).frames.isEmpty else { return nil }
            return switch design.settings.source {
            case .none: nil
            case .photo: PhotoWidgetPart.photo.title
            case .album(_, let title): title
            }
        }

        struct LoadedImage {
            let image: Image
            let aspectRatio: Double
            let lumaGrid: PhotoWidgetLumaGrid?
        }

        func image(for design: PhotoWidgetDesign, at date: Date, slot: PhotoSlot) -> LoadedImage? {
            let settings = design.settings
            let snapshot = snapshot(of: design)
            guard let index = PhotoWidgetSnapshot.frameIndex(
                at: date, count: snapshot.frames.count, rotation: settings.rotation,
                order: settings.photoOrder, seed: design.directoryName
            ) else { return nil }
            let measuresLuma = WidgetTextColor.isSmart(hex: settings.textColorHex)
            let key = "\(design.id)-\(index)"
            if let cached = images[key] { return cached }
            guard let url = snapshot.imageURL(at: index, designId: design.id),
                  let cgImage = Self.decode(url, slot: slot, zoom: settings.photoScale)
            else { return nil }
            let aspect = cgImage.height > 0 ? Double(cgImage.width) / Double(cgImage.height) : 1
            // A timeline of fifteen-minute photos can name eight frames; only
            // the last few are kept decoded, so the extension holds a handful
            // of widget-sized bitmaps rather than every frame of the hour.
            if images.count >= Self.cachedImageLimit { images.removeAll() }
            let loaded = LoadedImage(
                image: Image(decorative: cgImage, scale: 1),
                aspectRatio: aspect,
                // Only when the user asked for it: one 16×16 draw is cheap,
                // but a widget extension pays for every pass it does not need,
                // and a fixed swatch never asks this question.
                lumaGrid: measuresLuma ? PhotoWidgetLumaGrid.make(from: cgImage) : nil
            )
            images[key] = loaded
            return loaded
        }

        private static let cachedImageLimit = 3

        /// Decodes straight to widget size: a 1600px frame decoded whole is
        /// about 7 MB, and the extension's ceiling is a few times that.
        private static func decode(_ url: URL, slot: PhotoSlot, zoom: Double) -> CGImage? {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let decodePixels = PhotoWidgetSnapshot.decodePixels(
                image: source.uprightPixelSize, filling: slot.size, scale: slot.scale, zoom: zoom
            )
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: decodePixels,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }

    private func entry(
        for date: Date,
        configuration: ConfigurePhotoWidgetIntent,
        payload: Payload,
        slot: PhotoSlot?,
        prepared: PhotoWidgetDesign? = nil
    ) -> PhotoWidgetEntry {
        let design = prepared ?? payload.design(for: configuration)
        let loaded = slot.flatMap { payload.image(for: design, at: date, slot: $0) }
        return PhotoWidgetEntry(
            date: date,
            designName: design.name,
            settings: design.settings,
            image: loaded?.image,
            weather: payload.weather,
            calendarSnapshot: design.settings.showsCalendar ? payload.calendarSnapshot : nil,
            pendingTitle: payload.pendingTitle(for: design),
            imageAspectRatio: loaded?.aspectRatio ?? 1,
            lumaGrid: loaded?.lumaGrid
        )
    }
}

/// The space a widget's photo has to fill. Nil on the Lock Screen, which
/// draws no photo and should not pay for decoding one.
struct PhotoSlot {
    let size: CGSize
    let scale: Double

    init?(_ context: TimelineProviderContext) {
        switch context.family {
        case .accessoryRectangular, .accessoryInline, .accessoryCircular: return nil
        default: break
        }
        size = context.displaySize
        scale = context.environmentVariants.displayScale?.max().map(Double.init) ?? 3
    }
}

extension CGImageSource {
    /// Pixel size as displayed, read from the header without decoding.
    var uprightPixelSize: CGSize {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(self, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double
        else { return .zero }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
}

/// The one widget that shows what the user made in ShotDex. Which saved widget
/// it shows is answered per placed widget in Edit Widget.
struct PhotoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: PhotoWidgetIdentity.widgetKind,
            intent: ConfigurePhotoWidgetIntent.self,
            provider: PhotoWidgetProvider()
        ) { entry in
            // The background is chosen inside the view, where the family is
            // known: a Lock Screen accessory has no photo behind it, and
            // painting one there would show as a grey block.
            PhotoWidgetView(entry: entry)
        }
        .configurationDisplayName("Custom Widget")
        .description(
            "A widget you made in ShotDex. Add one for each, then touch and hold it, tap Edit Widget, and choose which to show."
        )
        .supportedFamilies(PhotoWidgetFamilies.home + [
            .accessoryRectangular, .accessoryInline, .accessoryCircular,
        ])
    }
}

/// The Home Screen sizes the photo widgets come in. Tall is
/// `systemExtraLargePortrait` (iOS 27: the Duo's inner screen, iPad); Extra
/// Large only ever appears on an iPad, which is where iOS offers it.
enum PhotoWidgetFamilies {
    static var home: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        return families
    }
}

struct PhotoWidgetBackground: View {
    let entry: PhotoWidgetEntry

    var body: some View {
        ZStack {
            if let image = entry.image {
                PhotoWidgetImageLayer(image: image, settings: entry.settings)
            } else {
                Color.black
            }
            if entry.settings.effectArea == .wholePhoto {
                PhotoWidgetEffectLayer(
                    image: entry.image, settings: entry.settings, aspectRatio: entry.imageAspectRatio
                )
            }
            if entry.settings.legibility == .scrim {
                PhotoWidgetScrim(anchor: entry.settings.anchor)
            }
        }
    }
}

struct PhotoWidgetView: View {
    let entry: PhotoWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(widgetURL)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular, .accessoryInline, .accessoryCircular:
            // The Lock Screen draws these in one colour on the wallpaper, so
            // the typeface, colour, placement and photo the user set for the
            // Home Screen have nothing to act on here; only the data does.
            PhotoWidgetAccessoryView(entry: entry, family: family)
                .containerBackground(.clear, for: .widget)
        default:
            GeometryReader { proxy in
                ZStack {
                    PhotoWidgetPositionedFace(
                        entry: entry,
                        size: proxy.size,
                        isCompact: family == .systemSmall
                    )
                    if let pending = entry.pendingTitle {
                        // The photos are not copied yet: say so rather than
                        // showing black and looking broken.
                        PhotoWidgetPendingBanner(title: pending)
                    }
                }
            }
            .containerBackground(for: .widget) {
                PhotoWidgetBackground(entry: entry)
            }
        }
    }

    /// A tap opens what the widget is showing: the photo itself when the user
    /// picked one. Otherwise, when the Music line is asking for access, the
    /// tap goes to the widget list in ShotDex, where it can be given — on Medium and up the
    /// line carries its own link as well, so a picked photo keeps its tap.
    private var widgetURL: URL? {
        if case .photo(let assetId) = entry.settings.source {
            return WidgetDeepLink.photo(assetId: assetId).url
        }
        if let music = entry.music, music.access != .allowed {
            return WidgetDeepLink.widgetSettings.url
        }
        return nil
    }
}

/// The face, placed where the user dragged it.
///
/// Measuring the block before offsetting it is what keeps a block dragged
/// towards an edge inside the widget: the anchor says which fraction of the
/// free space it sits at, and the free space is the widget less the block.
struct PhotoWidgetPositionedFace: View {
    let entry: PhotoWidgetEntry
    let size: CGSize
    let isCompact: Bool

    @State private var contentSize: CGSize = .zero
    @Environment(\.widgetContentMargins) private var margins

    /// The margin the text keeps from the widget's own edges.
    private static let inset: CGFloat = 4

    var body: some View {
        PhotoWidgetArrangedFace(
            date: entry.date,
            settings: entry.settings,
            size: size,
            weather: entry.weather,
            calendarSnapshot: entry.calendarSnapshot,
            isCompact: isCompact,
            lumaGrid: entry.lumaGrid,
            imageAspectRatio: entry.imageAspectRatio
        ) { _, _ in EmptyView() }
        .photoWidgetBehindTextEffect(
            image: entry.image,
            settings: entry.settings,
            aspectRatio: entry.imageAspectRatio,
            size: size,
            margins: margins
        )
        .environment(\.photoWidgetMusic, entry.music)
        .environment(\.photoWidgetMusicIsLive, true)
    }
}


/// Shown while the photo or album chosen is waiting for the app to copy it
/// across.
struct PhotoWidgetPendingBanner: View {
    let title: String

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "photo.badge.arrow.down")
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text("Open ShotDex to copy these photos")
                .font(.caption2)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}
