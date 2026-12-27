import SwiftUI

/// The board's slider: a 3pt rail, the fill from the zero point outward
/// (from the left for a one-way control), a tick at zero, a 12pt knob.
/// Drag to change; double-click resets; arrow keys step by 1%.
struct MacEditorSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let isBipolar: Bool
    let begin: () -> Void
    let change: (Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// A coloured rail (the mixer's hues, a saturation ramp) in place of the
    /// grey one; no white fill then, the knob reads against the colour.
    var track: [Color]? = nil
    /// The value when the drag began: the pointer moves it by its travel.
    @State private var dragOrigin: Double?

    private func fraction(_ v: Double) -> CGFloat {
        CGFloat((min(range.upperBound, max(range.lowerBound, v)) - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let origin = isBipolar ? fraction(0) : 0
            let at = fraction(value)
            ZStack(alignment: .leading) {
                if let track {
                    Capsule().fill(LinearGradient(colors: track, startPoint: .leading, endPoint: .trailing)).frame(height: 3)
                } else {
                    Capsule().fill(MacTheme.Editor.sliderTrack).frame(height: 3)
                    Capsule().fill(Color.white.opacity(0.85))
                        .frame(width: abs(at - origin) * width, height: 3)
                        .offset(x: min(at, origin) * width)
                }
                if isBipolar, track == nil {
                    Rectangle().fill(MacTheme.Editor.secondaryText).frame(width: 1, height: 8).offset(x: origin * width - 0.5)
                }
                Circle().fill(Color.white)
                    .frame(width: 12, height: 12)
                    .shadow(color: .black.opacity(0.4), radius: 1, y: 0.5)
                    .offset(x: at * width - 6)
            }
            .frame(height: geometry.size.height)
            .contentShape(Rectangle())
            // Double-click resets; a click alone moves nothing; a drag moves the
            // value by how far the pointer goes, wherever it was grabbed.
            .onTapGesture(count: 2) { reset() }
            .gesture(DragGesture(minimumDistance: 3).onChanged { drag in
                if dragOrigin == nil { dragOrigin = value; begin() }
                let delta = Double(drag.translation.width / max(1, width)) * (range.upperBound - range.lowerBound)
                change(min(range.upperBound, max(range.lowerBound, (dragOrigin ?? value) + delta)))
            }.onEnded { _ in
                dragOrigin = nil
                end()
            })
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 100
            begin()
            change(value + (direction == .increment ? step : -step))
            end()
        }
    }
}
