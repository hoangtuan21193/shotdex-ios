import ImageIO
import SwiftUI
import WidgetKit

/// "On This Day": the photos this date holds in previous years.
///
/// It reads the day files the app leaves in the App Group and never the photo
/// library — the rule the Gear widget set (§7.4b) and for the same reason.
/// One entry per day, so the widget rolls over at local midnight instead of
/// showing yesterday's date over yesterday's photos.
struct OnThisDayEntry: TimelineEntry {
    let date: Date
    let snapshot: OnThisDaySnapshot?
    let images: [Image]
}

struct OnThisDayProvider: TimelineProvider {
    func placeholder(in context: Context) -> OnThisDayEntry {
        OnThisDayEntry(date: .now, snapshot: nil, images: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (OnThisDayEntry) -> Void) {
        completion(entry(for: .now, slot: PhotoSlot(context), family: context.family))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<OnThisDayEntry>) -> Void) {
        let calendar = Calendar.current
        let slot = PhotoSlot(context)
        // Today and tomorrow, not every day on file: each entry holds its
        // decoded photos until the timeline is handed over. The rebuild after
        // tomorrow reads the next file without the app being opened.
        let days = (0...1).compactMap {
            calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: .now))
        }
        // The first entry is "now" so an installed widget draws immediately;
        // the rest land on each following midnight, which is when the day the
        // widget is describing actually changes.
        var entries = [entry(for: .now, slot: slot, family: context.family)]
        entries.append(contentsOf: days.dropFirst().map { entry(for: $0, slot: slot, family: context.family) })
        // Rebuilt when tomorrow ends: the next day's file is read if there is
        // one, and the invite state is honest if there is not.
        let end = days.last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } ?? .now
        completion(Timeline(entries: entries, policy: .after(end)))
    }

    /// How many photos a family draws, and into how many rows and columns.
    private static func grid(for family: WidgetFamily) -> (photos: Int, columns: Int) {
        switch family {
        case .accessoryRectangular, .accessoryInline, .accessoryCircular: (0, 1)
        case .systemSmall, .systemMedium: (1, 1)
        case .systemLarge: (4, 2)
        case .systemExtraLarge: (OnThisDaySnapshot.maxPhotos, 3)
        default: (OnThisDaySnapshot.maxPhotos, 2)
        }
    }

    private func entry(for date: Date, slot: PhotoSlot?, family: WidgetFamily) -> OnThisDayEntry {
        let key = WidgetSharedContainer.dayKey(for: date)
        var snapshot = OnThisDaySnapshot.read(dayKey: key)
        // A photo whose file will not decode is dropped from the snapshot as
        // well as from the images, so image N and photo N — and its year
        // caption — stay the same photo.
        var images: [Image] = []
        var kept: [OnThisDaySnapshot.Photo] = []
        let grid = Self.grid(for: family)
        let count = slot == nil ? 0 : min(grid.photos, snapshot?.photos.count ?? 0)
        let rows = OnThisDaySnapshot.gridRows(count: count, columns: grid.columns)
        for index in snapshot?.photos.indices ?? (0..<0) where images.count < count {
            // Large draws its own grid, whose widest tile is two thirds.
            let inRow = rows.first { $0.contains(images.count) }?.count ?? 1
            let share = count == 1 ? 1 : family == .systemLarge ? 2.0 / 3 : 1 / Double(inRow)
            guard let slot, let url = snapshot?.imageURL(at: index),
                  let image = Self.downsampled(
                      url,
                      filling: CGSize(
                          width: slot.size.width * share, height: slot.size.height / Double(max(1, rows.count))
                      ),
                      scale: slot.scale
                  ),
                  let photo = snapshot?.photos[index]
            else { continue }
            images.append(Image(decorative: image, scale: 1))
            kept.append(photo)
        }
        snapshot?.photos = kept
        return OnThisDayEntry(date: date, snapshot: snapshot, images: images)
    }

    /// Decodes straight to tile size: six 1600 px frames decoded whole would
    /// be about 40 MB, past what a widget extension is allowed.
    private static func downsampled(_ url: URL, filling tile: CGSize, scale: Double) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let maxPixels = PhotoWidgetSnapshot.decodePixels(
            image: source.uprightPixelSize, filling: tile, scale: scale, cap: OnThisDaySnapshot.tilePixels
        )
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

struct OnThisDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: OnThisDaySnapshot.widgetKind,
            provider: OnThisDayProvider()
        ) { entry in
            OnThisDayWidgetView(entry: entry)
        }
        .configurationDisplayName("On This Day")
        .description("The photos you took on this date in past years.")
        .supportedFamilies(PhotoWidgetFamilies.home + [.accessoryRectangular])
    }
}

struct OnThisDayWidgetView: View {
    let entry: OnThisDayEntry
    @Environment(\.widgetFamily) private var family

    private var hasPhotos: Bool { !entry.images.isEmpty }

    var body: some View {
        content
            // The small family is one photo edge to edge, so the photo is the
            // widget's background and the caption is the only content — that
            // is what keeps the caption inside the system's content margins
            // instead of being laid out against an overflowing image.
            .containerBackground(for: .widget) {
                if family == .systemSmall, let hero = entry.images.first {
                    fill(hero)
                } else {
                    Rectangle().fill(.fill.tertiary)
                }
            }
            .widgetURL(
                WidgetDeepLink.onThisDay(
                    dayKey: entry.snapshot?.dayKey ?? WidgetSharedContainer.dayKey(for: entry.date)
                ).url
            )
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular:
            lockScreen
        case .systemLarge:
            large
        case .systemExtraLarge:
            yearGrid(columns: 3)
        case .systemMedium:
            medium
        default:
            if #available(iOS 27.0, *), family == .systemExtraLargePortrait {
                yearGrid(columns: 2)
            } else {
                small
            }
        }
    }

    // MARK: Families

    /// Tall and Extra Large: one tile per year, every row full
    /// (`OnThisDaySnapshot.gridRows`), so three years fill the widget as
    /// one wide tile over two instead of leaving empty slots.
    private func yearGrid(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if hasPhotos {
                HStack(alignment: .firstTextBaseline) {
                    Text(dateLine)
                        .font(.headline)
                    Spacer(minLength: 0)
                    Text(countLine)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 6) {
                    ForEach(
                        Array(OnThisDaySnapshot.gridRows(count: entry.images.count, columns: columns).enumerated()),
                        id: \.offset
                    ) { _, row in
                        HStack(spacing: 6) {
                            ForEach(row, id: \.self) { index in
                                tile(at: index)
                            }
                        }
                    }
                }
            } else {
                empty
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("On This Day")
                .font(.caption2.weight(.semibold))
            Text(countLine)
                .font(.headline)
                .monospacedDigit()
            Text(yearsLine)
                .font(.caption2)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var small: some View {
        Group {
            if entry.images.first != nil {
                VStack(alignment: .leading, spacing: 1) {
                    Text(heroYearLine)
                        .font(.caption.weight(.semibold))
                    Text(countLine)
                        .font(.caption2)
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
            } else {
                empty
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private var medium: some View {
        HStack(spacing: 10) {
            if hasPhotos {
                ZStack(alignment: .bottomLeading) {
                    fill(entry.images[0])
                    captionScrim
                    Text(heroYearLine)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(8)
                }
                .frame(width: 118)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text("On This Day")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(dateLine)
                        .font(.headline)
                    Text(countLine)
                        .font(.subheadline)
                        .monospacedDigit()
                    Text(yearsLine)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                empty
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            if hasPhotos {
                HStack(alignment: .firstTextBaseline) {
                    Text(dateLine)
                        .font(.headline)
                    Spacer(minLength: 0)
                    Text(countLine)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                // One tile per year the day holds, biggest first: the point of
                // the widget is the span, not a single frame.
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        tile(at: 0)
                            .gridCellColumns(entry.images.count > 1 ? 2 : 3)
                        if entry.images.count > 1 {
                            tile(at: 1)
                        }
                    }
                    if entry.images.count > 2 {
                        GridRow {
                            tile(at: 2)
                            if entry.images.count > 3 {
                                tile(at: 3)
                                    .gridCellColumns(2)
                            } else {
                                Color.clear.gridCellColumns(2)
                            }
                        }
                    }
                }
            } else {
                empty
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Pieces

    private func tile(at index: Int) -> some View {
        ZStack(alignment: .bottomLeading) {
            if entry.images.indices.contains(index) {
                fill(entry.images[index])
                captionScrim
                Text(yearLabel(at: index))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// A photo filling its slot. The explicit frame and the clip are the
    /// point: a `scaledToFill` image is larger than the space it is given, and
    /// a stack sized by it lays its other children out against the overflow —
    /// which put the caption off the left edge of the widget.
    private func fill(_ image: Image) -> some View {
        GeometryReader { proxy in
            image
                .resizable()
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
    }

    /// Enough gradient under a caption to read it on a bright photo, and no
    /// more: the picture is the content.
    private var captionScrim: some View {
        LinearGradient(
            colors: [.black.opacity(0.55), .clear],
            startPoint: .bottom,
            endPoint: .center
        )
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nothing on this day")
                .font(.headline)
            Text("Open ShotDex so it can look through your library.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Copy

    private var dateLine: String {
        entry.date.formatted(.dateTime.day().month(.wide))
    }

    private var countLine: String {
        let count = entry.snapshot?.photoCount ?? 0
        return count == 1 ? "1 photo" : "\(count.formatted()) photos"
    }

    private var yearsLine: String {
        guard let years = entry.snapshot?.years, !years.isEmpty else { return "No past years yet" }
        return years.prefix(4).map(String.init).joined(separator: " · ")
    }

    private var heroYearLine: String { yearLabel(at: 0) }

    private func yearLabel(at index: Int) -> String {
        guard let photo = entry.snapshot?.photos[safe: index] else { return "" }
        let yearsAgo = Calendar.current.component(.year, from: entry.date) - photo.year
        if yearsAgo <= 0 { return String(photo.year) }
        return yearsAgo == 1 ? "1 year ago" : "\(yearsAgo) years ago"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
