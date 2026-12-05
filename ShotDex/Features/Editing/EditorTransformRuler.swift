import SwiftUI
import UIKit

/// The Transform ruler at the photo's foot (FS-03.17 §5 D11, board PH07):
/// swipe sideways to turn the photo ±45° in tenths, a detent at 0 with a
/// tick of haptics, and the value above the centre line resets to 0 when
/// tapped. It replaces the panel's Angle slider. The arithmetic lives in
/// `TransformAngleMath`; this view only draws and forwards.
struct EditorTransformRuler: View {
    @Environment(\.theme) private var theme
    let degrees: Double
    /// A drag began / moved / ended: one history step for the whole swipe.
    let onBegin: () -> Void
    let onChange: (Double) -> Void
    let onEnd: () -> Void
    /// One-step changes: the value tapped back to 0, a VoiceOver swipe.
    let onSet: (Double) -> Void

    @State private var dragStart: Double?
    /// The finger's sideways travel when the drag was claimed: the angle
    /// follows the movement after that, so it does not jump by the threshold.
    @State private var dragOriginX: CGFloat = 0
    @State private var isSnapped = false

    private typealias Metrics = TransformAngleMath

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Metrics.rulerCornerRadius, style: .continuous)
                .fill(theme.tools.rulerPlate)
            Canvas { context, size in
                let middle = size.width / 2
                for tick in Metrics.ticks(current: degrees, halfWidth: middle) {
                    let x = middle + tick.offset
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: tick.isMajor ? Metrics.majorTickTop : Metrics.minorTickTop))
                    path.addLine(to: CGPoint(x: x, y: Metrics.tickBottom))
                    context.stroke(
                        path,
                        with: .color(tick.isMajor ? theme.tools.rulerMajorTick : theme.tools.rulerMinorTick),
                        lineWidth: Metrics.tickWidth
                    )
                }
                var line = Path()
                line.move(to: CGPoint(x: middle, y: Metrics.centerLineTop))
                line.addLine(to: CGPoint(x: middle, y: Metrics.centerLineBottom))
                context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: Metrics.centerLineWidth, lineCap: .round))
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.rulerCornerRadius, style: .continuous))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Angle")
        .accessibilityValue(Metrics.valueText(degrees))
        .accessibilityHint("Swipe up or down to turn the photo a tenth of a degree")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSet(Metrics.adjusted(degrees, increment: true))
            case .decrement: onSet(Metrics.adjusted(degrees, increment: false))
            @unknown default: break
            }
        }
        .overlay(alignment: .top) { value }
        // Over the value as well: a swipe that starts on the number still
        // turns the photo, and a tap (no movement) falls through to it.
        .highPriorityGesture(drag)
    }

    /// The reading, on the ruler's top edge (board: drawn 52×16, 1pt above
    /// it). Drawn small, touched at 44pt tall (DESIGN.md tier-D hit rule) —
    /// grown **downward only**, over the ruler: grown both ways it reached
    /// 14pt onto the photo and stole the crop frame's bottom edge handle.
    private var value: some View {
        Text(Metrics.valueText(degrees))
            .font(EditorTheme.rowValue)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(.white)
            .shadow(color: theme.tools.rulerValueShadow, radius: 1, y: 1)
            .frame(width: Metrics.valueSize.width, height: Metrics.valueSize.height)
            .padding(.bottom, Metrics.valueTouchGrowth)
            .contentShape(Rectangle())
            .padding(.bottom, -Metrics.valueTouchGrowth)
            .onTapGesture {
                guard degrees != 0 else { return }
                onSet(0)
                // A reset, not a detent: the rigid tap, not the selection tick.
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            }
            .offset(y: -1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Reset Angle")
            .accessibilityValue(Metrics.valueText(degrees))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(degrees == 0 ? "" : "Puts the photo back to level")
            .accessibilityAction { onSet(0) }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: OverlayHandleMath.dragThreshold)
            .onChanged { gesture in
                if dragStart == nil {
                    // A vertical flick that starts on the ruler is not a turn.
                    guard Metrics.isSideways(gesture.translation) else { return }
                    dragStart = degrees
                    dragOriginX = gesture.translation.width
                    isSnapped = degrees == 0
                    onBegin()
                }
                guard let dragStart else { return }
                let result = Metrics.angle(start: dragStart, rulerTranslation: gesture.translation.width - dragOriginX)
                if result.isSnapped, !isSnapped {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                isSnapped = result.isSnapped
                if result.degrees != degrees { onChange(result.degrees) }
            }
            .onEnded { _ in
                guard dragStart != nil else { return }
                dragStart = nil
                onEnd()
            }
    }
}

/// Rotate 90° and Flip as glass discs on the photo's top-leading corner
/// (board PH07), out of the Crop panel row.
struct EditorTransformDiscs: View {
    @Bindable var controller: PhotoEditorController

    private static var size: CGFloat { EditorLayoutMetrics.editorFloatingCommandButtonSize }
    static var width: CGFloat { size * 2 + TransformAngleMath.discSpacing }

    var body: some View {
        HStack(spacing: TransformAngleMath.discSpacing) {
            disc("rotate.right", label: "Rotate 90°") { controller.rotate() }
            disc("arrow.left.and.right.righttriangle.left.righttriangle.right", label: "Flip horizontal") {
                controller.flip()
            }
        }
    }

    private func disc(_ systemName: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(EditorTheme.commandGlyph)
                .foregroundStyle(.white)
                .frame(width: Self.size, height: Self.size)
                .background { Color.clear.editorGlass(Circle()) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityLabel(label)
    }
}
