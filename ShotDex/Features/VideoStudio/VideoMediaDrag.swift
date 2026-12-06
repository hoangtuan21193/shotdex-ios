import SwiftUI
import UIKit

/// What the drag draws over the whole studio (FS-12.09 §5): a 70pt ghost of
/// the lifted item under the finger — 1.1×, tilted −3°, a 2pt white edge, a
/// count when it carries several — and, over a drop target, a 4pt white
/// line on the seam with "+ 0:14.2" above it.
struct VideoMediaDragOverlay: View {
    let model: VideoStudioModel

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            if let drag = model.mediaDrag {
                ZStack(alignment: .topLeading) {
                    if let target = drag.target {
                        let line = target.line.offsetBy(dx: -origin.x, dy: -origin.y)
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: line.width, height: line.height)
                            .shadow(color: .black.opacity(0.5), radius: 3)
                            .position(x: line.midX, y: line.midY)
                        Text(verbatim: "+ " + VideoStudioMetrics.compactTimecode(target.boundary.time))
                            .font(EditorTheme.font(.caption, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .frame(width: 68, height: 20)
                            .background(Capsule().fill(Color.white))
                            // Kept on screen when the seam is near an edge.
                            .position(
                                x: min(max(line.midX, 38), proxy.size.width - 38),
                                y: line.minY - 14
                            )
                            .accessibilityIdentifier("mediaDropPill")
                    }
                    ghost(drag)
                        .position(x: drag.location.x - origin.x, y: drag.location.y - origin.y)
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func ghost(_ drag: VideoMediaDrag) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.1))
            .overlay {
                if let image = model.mediaDragImage {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 70, height: 70)
            .clipped()
            .overlay(Rectangle().strokeBorder(Color.white, lineWidth: 2))
            .overlay(alignment: .topLeading) {
                if drag.picks.count > 1 {
                    Text(verbatim: "\(drag.picks.count)")
                        .font(EditorTheme.font(.footnote, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 21, height: 21)
                        .background(Circle().fill(Color.white))
                        .offset(x: -8, y: -8)
                }
            }
            .scaleEffect(drag.isReturning ? 1 : 1.1)
            .rotationEffect(.degrees(drag.isReturning ? 0 : -3))
            .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
            .opacity(drag.isReturning ? 0.6 : 1)
            .accessibilityIdentifier("mediaDragGhost")
    }
}
