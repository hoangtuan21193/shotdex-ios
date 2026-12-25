import ImageIO
import SwiftUI
import UIKit

/// Everything a saved widget draws, read from the same files the widget
/// reads — so a face in the app cannot show what the Home Screen would not.
struct WidgetFaceContent {
    var image: Image?
    var imageAspectRatio: Double = 1
    var lumaGrid: PhotoWidgetLumaGrid?
    var weather: WeatherSnapshot?
    var calendar: CalendarSnapshot?
    var music: MusicNowPlaying?

    /// `maxPixels` is the longest edge the photo is decoded at: a row in the
    /// list has no use for the 1600 the editor's preview gets.
    @MainActor
    static func load(for design: PhotoWidgetDesign, maxPixels: Int = 480) async -> WidgetFaceContent {
        let settings = design.settings
        var content = WidgetFaceContent(
            weather: settings.showsWeather ? WeatherSnapshot.read() : nil,
            calendar: settings.showsCalendar ? events() : nil,
            music: settings.showsMusic ? music() : nil
        )
        let snapshot = PhotoWidgetSnapshot.read(designId: design.id).matching(settings.source)
        let index = PhotoWidgetSnapshot.frameIndex(
            at: .now, count: snapshot.frames.count, rotation: settings.rotation,
            order: settings.photoOrder, seed: design.directoryName
        )
        guard let index, let url = snapshot.imageURL(at: index, designId: design.id) else { return content }
        // Off the main actor: the brightness grid is one 16×16 draw, but the
        // decode that feeds it is not.
        let loaded = await Task.detached(priority: .userInitiated) {
            () -> (image: CGImage, luma: PhotoWidgetLumaGrid?)? in
            guard let image = decode(url, maxPixels: maxPixels) else { return nil }
            return (image, PhotoWidgetLumaGrid.make(from: image))
        }.value
        guard let loaded else { return content }
        content.image = Image(decorative: loaded.image, scale: 1)
        content.imageAspectRatio = loaded.image.height > 0
            ? Double(loaded.image.width) / Double(loaded.image.height) : 1
        content.lumaGrid = loaded.luma
        return content
    }

    /// The coming events: the file the app wrote, or a read right now — which
    /// never asks for access, and says so when there is none.
    static func events() -> CalendarSnapshot {
        CalendarSnapshot.read() ?? CalendarEventReader.snapshot()
    }

    /// The song on a Music line: the real one when Apple Music has one, a
    /// sample otherwise so the line can be seen and placed, and what the
    /// widget itself says when access is missing.
    @MainActor
    static func music() -> MusicNowPlaying {
        let playing = MusicNowPlayingReader.read()
        return playing.access == .allowed && !playing.hasItem ? .sample : playing
    }

    private nonisolated static func decode(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// A widget's own face at its own point size, scaled down — a picture of the
/// widget, not of a generic icon. The list's rows, the editor's mini strip,
/// New Widget's preview and the picture in Edit Widget are all this.
struct WidgetFaceThumbnail: View {
    let settings: PhotoWidgetSettings
    let content: WidgetFaceContent
    var date: Date = .now
    var family: PhotoWidgetPreviewFamily = .medium
    let width: CGFloat
    var cornerRadius: CGFloat = AppTheme.Radius.sm

    var body: some View {
        let size = family.pointSize
        let margin = family.contentMargin
        let face = CGSize(width: max(0, size.width - margin * 2), height: max(0, size.height - margin * 2))
        let scale = width / size.width
        ZStack {
            if let image = content.image {
                PhotoWidgetImageLayer(image: image, settings: settings, aspectRatio: content.imageAspectRatio)
            } else {
                // What the Home Screen draws behind a widget with no photo.
                Color.black
            }
            if settings.effectArea == .wholePhoto {
                PhotoWidgetEffectLayer(image: content.image, settings: settings, aspectRatio: content.imageAspectRatio)
            }
            if settings.legibility == .scrim {
                PhotoWidgetScrim(anchor: settings.anchor)
            }
            // Inside the margin the Home Screen keeps, so the lines land in
            // the same place.
            PhotoWidgetArrangedFace(
                date: date,
                settings: settings,
                size: face,
                weather: content.weather,
                calendarSnapshot: content.calendar,
                isCompact: family.isCompact,
                lumaGrid: content.lumaGrid,
                imageAspectRatio: content.imageAspectRatio,
                overlay: { _, _ in EmptyView() }
            )
            .photoWidgetBehindTextEffect(
                image: content.image, settings: settings, aspectRatio: content.imageAspectRatio, size: face,
                margins: EdgeInsets(top: margin, leading: margin, bottom: margin, trailing: margin)
            )
            .frame(width: face.width, height: face.height)
            .padding(margin)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: width, height: size.height * scale, alignment: .topLeading)
        .clipShape(RoundedRectangle.app(cornerRadius))
        .environment(\.photoWidgetMusic, content.music)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The square picture Edit Widget shows beside the name.
    @MainActor
    static func jpegData(for design: PhotoWidgetDesign, content: WidgetFaceContent) -> Data? {
        let family = PhotoWidgetPreviewFamily.small
        let renderer = ImageRenderer(content: WidgetFaceThumbnail(
            settings: design.settings, content: content, family: family,
            width: family.pointSize.width, cornerRadius: 0
        ))
        renderer.scale = 2
        renderer.isOpaque = true
        return renderer.uiImage?.jpegData(compressionQuality: 0.8)
    }
}
