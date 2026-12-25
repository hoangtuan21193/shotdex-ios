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
            // A widget with nothing at all on it still draws its "ShotDex"
            // line, and that line has no group of its own. A photo on its own
            // is something: nothing is written over it.
            if groups.isEmpty, settings.source == .none {
                PhotoWidgetFace(
                    date: date, settings: settings, width: size.width, height: size.height,
                    weather: weather, calendarSnapshot: calendarSnapshot,
                    isCompact: isCompact, components: [],
                    textColor: smartColor(forRect: CGRect(origin: .zero, size: size))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.anchor.alignment)
            }
            PhotoWidgetGroupsLayout(widgetSize: size, anchors: groups.map(\.anchor), listGroup: listGroup) {
                ForEach(groups, id: \.anchor.hashValue) { group in
                    PhotoWidgetPlacedGroup(
                        date: date,
                        settings: settings,
                        size: size,
                        weather: weather,
                        calendarSnapshot: calendarSnapshot,
                        isCompact: isCompact,
                        components: group.components,
                        smartColor: smartColor(forRect: PhotoWidgetLayout.smartColorRect(anchor: group.anchor, in: size)),
                        overlay: overlay
                    )
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// The group holding the event list, which is offered the room the
    /// others leave rather than the whole widget. A month grid has one size
    /// and is placed like any other block.
    private var listGroup: Int? {
        guard settings.calendarStyle.showsEvents else { return nil }
        return groups.firstIndex { $0.components.contains(.calendar) }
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
    /// The subview holding the event list, if any.
    var listGroup: Int?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        widgetSize
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placement = rects(for: subviews)
        for (index, (subview, rect)) in zip(subviews, placement.rects).enumerated() {
            // The list is handed the same height it was measured with, so the
            // row count picked when measuring is the one drawn.
            let offer = index == listGroup && placement.listRoom != nil
                ? ProposedViewSize(width: rect.width, height: placement.listRoom)
                : ProposedViewSize(rect.size)
            subview.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                proposal: offer
            )
        }
    }

    /// Every block placed from its anchor and kept apart; then the list, in
    /// the real gap the others leave around its anchor, offered that gap's
    /// height so it shows as many rows as fit there (EX-02 §5b). The others
    /// do not move for the list — it is the one block that can shrink.
    private func rects(for subviews: Subviews) -> (rects: [CGRect], listRoom: CGFloat?) {
        let offer = ProposedViewSize(widgetSize)
        let sizes = subviews.map { $0.sizeThatFits(offer) }
        func stacked(_ sizes: [CGSize]) -> (rects: [CGRect], listRoom: CGFloat?) {
            (PhotoWidgetLayout.separated(
                PhotoWidgetLayout.anchoredRects(sizes: sizes, anchors: anchors, in: widgetSize),
                in: widgetSize
            ), nil)
        }
        guard let list = listGroup, subviews.indices.contains(list) else { return stacked(sizes) }
        let others = subviews.indices.filter { $0 != list }
        let placedOthers = PhotoWidgetLayout.separated(
            PhotoWidgetLayout.anchoredRects(
                sizes: others.map { sizes[$0] }, anchors: others.map { anchors[$0] }, in: widgetSize
            ),
            in: widgetSize
        )
        let anchor = anchors[list]
        func x(width: CGFloat) -> CGFloat { max(0, widgetSize.width - width) * anchor.x }
        let fullWidth = sizes[list].width
        // Columns compared on what is drawn, not on each block's clear
        // margin: two blocks whose margins alone touch sit side by side.
        let margin = PhotoWidgetArrangedFace<EmptyView>.inset
        let left = x(width: fullWidth) + margin
        let room = PhotoWidgetLayout.freeRoom(
            column: left...max(left, x(width: fullWidth) + fullWidth - margin),
            anchorY: anchor.y,
            obstacles: placedOthers.map { rect in
                rect.insetBy(dx: min(margin, rect.width / 2), dy: 0)
            },
            in: widgetSize
        )
        let roomHeight = room.upperBound - room.lowerBound
        var size = subviews[list].sizeThatFits(ProposedViewSize(width: fullWidth, height: roomHeight))
        size.width = min(size.width, fullWidth)
        // The list's group may hold lines that cannot shrink — a clock
        // anchored with it. When even those do not fit the gap, there is no
        // room to find: every block is pushed apart as before.
        // (Half a point of rounding is let through: every block carries a
        // clear 4pt margin, so that much never reaches drawn text.)
        guard size.height <= roomHeight + 0.5 else { return stacked(sizes) }
        let listRect = CGRect(
            x: x(width: size.width),
            y: PhotoWidgetLayout.placedY(height: size.height, in: room, anchorY: anchor.y),
            width: size.width,
            height: size.height
        )
        var result = Array(repeating: CGRect.zero, count: subviews.count)
        for (index, rect) in zip(others, placedOthers) { result[index] = rect }
        result[list] = listRect
        return (result, roomHeight)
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
            textColor: smartColor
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
