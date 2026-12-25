import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

/// The one widget that draws over a photo the user chose.
///
/// Which design it wears is answered in the Home Screen's own Edit Widget
/// menu, so two of them can sit side by side looking nothing alike. The
/// settings file says what each design draws, and everything it draws — the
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
    /// Set when this widget was pointed at an album on the Home Screen whose
    /// photos the app has not rendered yet.
    var pendingAlbum: WidgetAlbumCatalog.Album?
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
        let prepared = payload.resolve(configuration: configuration)
        let (settings, resolved) = (prepared.settings, prepared.resolved)
        // A source chosen on the Home Screen has no pictures until the app has
        // rendered them, so the ask is left where the app will find it.
        if let pending = resolved.pendingSource {
            PhotoWidgetFrameRequests.request(
                albumId: pending.id,
                title: pending.title,
                source: pending.kind == .photo ? .photo : .album
            )
        }

        PhotoWidgetSnapshot.markInUse(directoryName: resolved.frameDirectoryName)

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
            let frameCount = payload.snapshot(named: resolved.frameDirectoryName).frames.count
            let drawn = PhotoWidgetSnapshot.leadingDates(dates, showingAtMost: Self.maximumPhotos) {
                PhotoWidgetSnapshot.frameIndex(
                    at: $0, count: frameCount, rotation: settings.rotation,
                    order: settings.photoOrder, seed: resolved.frameDirectoryName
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
        if resolved.pendingSource != nil {
            next = min(next, calendar.date(byAdding: .minute, value: 15, to: start) ?? end)
        }
        let policy: TimelineReloadPolicy = .after(next)
        return Timeline(entries: entries, policy: policy)
    }

    /// Everything read off disk once per timeline build, with the pictures
    /// decoded lazily and kept.
    private final class Payload {
        var settings = PhotoWidgetSettingsFile.read()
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

        /// Folds the Home Screen menu's answer into the shared settings — once
        /// per change — then says where this widget's pictures live.
        func resolve(
            configuration: ConfigurePhotoWidgetIntent
        ) -> (
            design: PhotoWidgetDesign,
            settings: PhotoWidgetSettings,
            resolved: PhotoWidgetResolvedConfiguration
        ) {
            // A widget placed before it was configured, or one whose design
            // the user deleted, falls back to the first design rather than
            // drawing nothing.
            let design = self.settings.design(id: configuration.design?.id)
            var settings = design.settings
            let signature = PhotoWidgetIntentApplication.signature(
                photoId: configuration.photo?.id,
                albumId: configuration.album?.id,
                rotationRawValue: configuration.rotation.rotation?.rawValue,
                dimming: configuration.dimming.dimming
            )
            let changed = PhotoWidgetIntentApplication.apply(
                to: &settings,
                photoId: configuration.photo?.id,
                photoLabel: configuration.photo?.label,
                albumId: configuration.album?.id,
                albumTitle: configuration.album.flatMap { $0.count > 0 ? $0.title : nil },
                rotation: configuration.rotation.rotation,
                dimming: configuration.dimming.dimming,
                signature: signature
            )
            // A widget whose design was deleted draws the first design with its
            // own photo laid over; writing that back would change the photo of
            // every widget that really wears the first design.
            let isDeletedDesign = configuration.design.map { chosen in
                !self.settings.designs.contains { $0.id == chosen.id }
            } ?? false
            if changed, !isDeletedDesign {
                // Written back so ShotDex's own Settings screen shows what was
                // chosen out here, and its preview matches the widget.
                var file = self.settings
                file[design.id] = settings
                file.write()
                self.settings = file
            }
            let resolved = PhotoWidgetResolvedConfiguration.resolve(
                designId: design.id,
                source: settings.source,
                snapshot: { self.snapshot(named: $0) }
            )
            return (design, settings, resolved)
        }

        struct LoadedImage {
            let image: Image
            let aspectRatio: Double
            let lumaGrid: PhotoWidgetLumaGrid?
        }

        func image(
            directoryName: String,
            at date: Date,
            rotation: PhotoWidgetSettings.Rotation,
            order: PhotoWidgetSettings.PhotoOrder,
            measuresLuma: Bool,
            slot: PhotoSlot,
            zoom: Double
        ) -> LoadedImage? {
            let snapshot = snapshot(named: directoryName)
            guard let index = PhotoWidgetSnapshot.frameIndex(
                at: date, count: snapshot.frames.count, rotation: rotation,
                order: order, seed: directoryName
            ) else { return nil }
            let key = "\(directoryName)-\(index)-\(measuresLuma)"
            if let cached = images[key] { return cached }
            guard let url = snapshot.imageURL(at: index, directoryName: directoryName),
                  let cgImage = Self.decode(url, slot: slot, zoom: zoom)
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

        func snapshot(named directoryName: String) -> PhotoWidgetSnapshot {
            if let cached = snapshots[directoryName] { return cached }
            let snapshot = PhotoWidgetSnapshot.read(directoryName: directoryName)
            snapshots[directoryName] = snapshot
            return snapshot
        }
    }

    private func entry(
        for date: Date,
        configuration: ConfigurePhotoWidgetIntent,
        payload: Payload,
        slot: PhotoSlot?,
        prepared: (
            design: PhotoWidgetDesign,
            settings: PhotoWidgetSettings,
            resolved: PhotoWidgetResolvedConfiguration
        )? = nil
    ) -> PhotoWidgetEntry {
        let prepared = prepared ?? payload.resolve(configuration: configuration)
        let loaded = slot.flatMap {
            payload.image(
                directoryName: prepared.resolved.frameDirectoryName,
                at: date,
                rotation: prepared.settings.rotation,
                order: prepared.settings.photoOrder,
                measuresLuma: WidgetTextColor.isSmart(hex: prepared.settings.textColorHex),
                slot: $0,
                zoom: prepared.settings.photoScale
            )
        }
        return PhotoWidgetEntry(
            date: date,
            designName: prepared.design.name,
            settings: prepared.settings,
            image: loaded?.image,
            weather: payload.weather,
            calendarSnapshot: prepared.settings.showsCalendar ? payload.calendarSnapshot : nil,
            pendingAlbum: prepared.resolved.pendingSource.map {
                WidgetAlbumCatalog.Album(id: $0.id, title: $0.title, count: 0)
            },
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

/// The one photo widget. Which design it wears is a per-instance answer given
/// in the Home Screen's Edit Widget menu, so two of them can look nothing
/// alike — which is the thing four fixed kinds could never do.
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
        .configurationDisplayName("Photo Widget")
        .description(
            "The time, the date, the month, today's events or the weather — over a photo or album you choose. Pick which of your designs this one wears."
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
                    if let pending = entry.pendingAlbum {
                        // The album was chosen here on the Home Screen, so the
                        // app has not had a chance to copy its photos yet. Say
                        // so rather than showing black and looking broken.
                        PhotoWidgetPendingBanner(albumTitle: pending.title)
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
    /// tap goes to Settings, where it can be given — on Medium and up the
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


/// Shown while an album picked in "Edit Widget" is waiting for the app to copy
/// its photos across.
struct PhotoWidgetPendingBanner: View {
    let albumTitle: String

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "photo.badge.arrow.down")
            Text(albumTitle)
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
