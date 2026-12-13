import SwiftUI

/// Every piece of a widget's face, each at its own position.
///
/// Shared by the widget and by the editor's preview, so what is arranged in
/// Settings is what the Home Screen draws. Pieces that share a position are
/// drawn as one stack — which is exactly how a widget that has never been
/// rearranged looked, and still looks.
struct PhotoWidgetArrangedFace<Overlay: View>: View {
    let date: Date
    let settings: PhotoWidgetSettings
    let size: CGSize
    var weather: WeatherSnapshot?
    var calendarSnapshot: CalendarSnapshot?
    var isCompact = false
    /// How bright the picture is behind the text, so the **Smart** colour can
    /// be worked out per block rather than once for the whole widget: a clock
    /// dragged onto a bright sky and a date left on dark rock want opposite
    /// answers, and one colour for both is how the old fixed swatches failed.
    var lumaGrid: PhotoWidgetLumaGrid?
    /// Width ÷ height of that picture — needed to know which part of it the
    /// widget is actually showing.
    var imageAspectRatio: Double = 1
    /// Read here so the height estimate for the other blocks sees the same
    /// song, and so the same Music line, as the blocks themselves.
    @Environment(\.photoWidgetMusic) private var music
    /// Drawn over each group, given the group's pieces: the editor uses it for
    /// the selection outline and handles; the widget passes nothing.
    @ViewBuilder var overlay: ([PhotoWidgetComponent], CGSize) -> Overlay

    /// The margin a piece keeps from the widget's own edges.
    static var inset: CGFloat { 4 }

    private var groups: [(anchor: PhotoWidgetSettings.Anchor, components: [PhotoWidgetComponent])] {
        PhotoWidgetLayout.groups(
            PhotoWidgetComponent.components(settings: settings),
            anchors: settings.componentAnchorsByComponent,
            blockAnchor: settings.anchor
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // A widget with nothing turned on still draws its "ShotDex" line,
            // and that line has no group of its own.
            if groups.isEmpty {
                PhotoWidgetFace(
                    date: date, settings: settings, width: size.width, height: size.height,
                    weather: weather, calendarSnapshot: calendarSnapshot,
                    isCompact: isCompact, components: [],
                    textColor: smartColor(forRect: CGRect(origin: .zero, size: size))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.anchor.alignment)
            }
            PhotoWidgetGroupsLayout(widgetSize: size, anchors: groups.map(\.anchor)) {
                ForEach(Array(groups.enumerated()), id: \.element.anchor.hashValue) { index, group in
                    PhotoWidgetPlacedGroup(
                        date: date,
                        settings: settings,
                        size: size,
                        weather: weather,
                        calendarSnapshot: calendarSnapshot,
                        isCompact: isCompact,
                        components: group.components,
                        smartColor: smartColor(forRect: PhotoWidgetLayout.smartColorRect(anchor: group.anchor, in: size)),
                        heightElsewhere: Self.heightOfOtherGroups(
                            groups.map(\.components), except: index, date: date, settings: settings, size: size,
                            isCompact: isCompact, music: music
                        ),
                        overlay: overlay
                    )
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// What every group but one takes, stacked, margins included: the room a
    /// calendar list in that one group has to leave. Counted as if the groups
    /// sat in one column — a list row may run the full width, so a block
    /// beside it is only safe if the list never reaches it, which nothing
    /// knows before drawing. Estimated from the settings, like the list's own
    /// budget, because WidgetKit draws once and measures nothing first.
    static func heightOfOtherGroups(
        _ groups: [[PhotoWidgetComponent]],
        except index: Int,
        date: Date,
        settings: PhotoWidgetSettings,
        size: CGSize,
        isCompact: Bool = false,
        music: MusicNowPlaying? = nil
    ) -> CGFloat {
        groups.indices.reduce(0) { total, other in
            guard other != index else { return total }
            let face = PhotoWidgetFace(
                date: date, settings: settings, width: size.width, height: size.height,
                isCompact: isCompact, components: groups[other], musicForEstimate: music
            )
            // `otherLinesHeight` adds the 4pt gap after every line, the
            // last one included; a block ends at its last line.
            return total + max(0, face.otherLinesHeight - 4) + inset * 2
        }
    }

    /// The Smart colour for one block, or nil when the user picked a fixed
    /// swatch (then the hex decides) or when there is nothing to measure.
    private func smartColor(forRect rect: CGRect) -> Color? {
        guard WidgetTextColor.isSmart(hex: settings.textColorHex) else { return nil }
        guard let lumaGrid else { return .white }
        let imageRect = PhotoWidgetImageLayer.normalizedImageRect(
            for: rect,
            in: size,
            aspectRatio: imageAspectRatio,
            scale: settings.photoScale,
            offsetX: settings.photoOffsetX,
            offsetY: settings.photoOffsetY
        )
        // Brightness is drawn over the photo (or behind the text), so it is
        // part of what the text stands on — a picture washed to −60 is a dark
        // background whatever the pixels underneath say.
        let luma = PhotoWidgetSettings.luma(
            lumaGrid.luma(inNormalizedRect: imageRect), brightness: settings.photoBrightness
        )
        return WidgetTextColor.smartColor(luma: luma)
    }
}

/// Places every group from its anchor and its own size, then moves apart
/// any two that would cover each other (`PhotoWidgetLayout.separated`).
///
/// A `Layout`, not state written back after a first pass: WidgetKit draws a
/// widget once, so sizes measured in `onAppear` would never reach the Home
/// Screen and the widget would place every block as if it were empty.
struct PhotoWidgetGroupsLayout: Layout {
    let widgetSize: CGSize
    /// One per subview, in the same order.
    let anchors: [PhotoWidgetSettings.Anchor]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        widgetSize
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let offer = ProposedViewSize(widgetSize)
        let rects = PhotoWidgetLayout.anchoredRects(
            sizes: subviews.map { $0.sizeThatFits(offer) },
            anchors: anchors,
            in: widgetSize
        )
        for (subview, rect) in zip(subviews, PhotoWidgetLayout.separated(rects, in: widgetSize)) {
            subview.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                proposal: ProposedViewSize(rect.size)
            )
        }
    }
}

/// One group: its lines, its margin, and the editor's overlay. Where it sits
/// is decided by `PhotoWidgetGroupsLayout`.
private struct PhotoWidgetPlacedGroup<Overlay: View>: View {
    let date: Date
    let settings: PhotoWidgetSettings
    let size: CGSize
    var weather: WeatherSnapshot?
    var calendarSnapshot: CalendarSnapshot?
    var isCompact: Bool
    let components: [PhotoWidgetComponent]
    /// Worked out from the group's anchor, not from where it was measured to
    /// land: WidgetKit draws once and never sees a size written back, so the
    /// Home Screen and the preview have to answer from the same inputs.
    let smartColor: Color?
    /// What the other groups take; see `heightOfOtherGroups`.
    var heightElsewhere: CGFloat = 0
    @ViewBuilder var overlay: ([PhotoWidgetComponent], CGSize) -> Overlay

    @State private var contentSize: CGSize = .zero

    private var inset: CGFloat { PhotoWidgetArrangedFace<EmptyView>.inset }

    var body: some View {
        PhotoWidgetFace(
            date: date,
            settings: settings,
            width: size.width,
            height: size.height,
            weather: weather,
            calendarSnapshot: calendarSnapshot,
            isCompact: isCompact,
            components: components,
            textColor: smartColor,
            heightAboveList: heightElsewhere
        )
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { contentSize = proxy.size }
                    .onChange(of: proxy.size) { _, new in contentSize = new }
            }
        }
        .overlay { overlay(components, contentSize) }
        .padding(inset)
    }
}

extension PhotoWidgetSettings {
    /// The stored positions, keyed by the component rather than by its raw
    /// string — the string is what goes in the file, this is what code reads.
    var componentAnchorsByComponent: [PhotoWidgetComponent: Anchor] {
        var result: [PhotoWidgetComponent: Anchor] = [:]
        for (key, anchor) in componentAnchors {
            guard let component = PhotoWidgetComponent(rawValue: key) else { continue }
            result[component] = anchor
        }
        return result
    }
}
