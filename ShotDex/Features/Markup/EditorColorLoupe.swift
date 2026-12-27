import ShotDexKit
import SwiftUI

/// Magnifying glass over the eyedropper finger: the photo blown up around the
/// crosshair with one cell per photo pixel, the cell being read outlined in the
/// middle, and the color's hex under it. A plain swatch said *what* was under
/// the finger but not *where* to move it — the fingertip covers the pixels, so
/// aiming at one of them needs the pixels drawn somewhere the finger is not.
///
/// Held above the fingertip and free to leave the photo with it: the glass is
/// chrome floating over the stage, so at the picture's edges it hangs over the
/// letterbox instead of being shoved back inside — pinning it to the photo
/// dragged the glass out from under the hand exactly where aiming is hardest.
struct EditorColorLoupe: View {
    @Environment(\.theme) private var theme
    /// The fingertip, unpinned — where the glass and the crosshair go.
    let point: CGPoint
    /// The same touch pinned to the photo — which pixel is being read. The two
    /// part company only once the finger has wandered past the edge, where the
    /// glass keeps showing the nearest column of real pixels.
    let anchor: CGPoint
    let readout: (color: Color, hex: String)?
    let image: UIImage
    let imageRect: CGRect
    /// The loupe lives inside the zoomed stack, so every length it draws is
    /// multiplied by the zoom on screen. All of them divide by it here: the glass
    /// is chrome, and chrome stays the same size under the finger at 100% and at
    /// 800% alike. Only the photo inside the glass magnifies.
    var zoomScale: CGFloat = 1

    private static let diameter: CGFloat = 84
    /// Photo pixels across the glass. 10 over 84pt is 8.4pt a pixel: still an
    /// easy cell to aim at, and the glass covers a quarter less of the photo.
    private static let pixelsAcross: CGFloat = 10
    private static let hexHeight: CGFloat = 18
    private static let hexSpacing: CGFloat = 5

    var body: some View {
        let scale = max(1, zoomScale)
        ZStack {
            glass
                .scaleEffect(1 / scale)
                .position(center(scale: scale))

            // Crosshair at the exact pixel being read, left uncovered by the
            // glass so the finger has something to aim with.
            Group {
                Rectangle().frame(width: 11 / scale, height: 1 / scale)
                Rectangle().frame(width: 1 / scale, height: 11 / scale)
            }
            .foregroundStyle(.white.opacity(0.9))
            .shadow(color: .black.opacity(0.6), radius: 1 / scale)
            .position(point)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Full height of the glass plus its hex label — the lift above the fingertip
    /// is measured from it.
    private static var height: CGFloat {
        diameter + hexSpacing + hexHeight
    }

    /// Straight above the finger, nothing clamped: the glass goes where the hand
    /// goes, off the edge of the picture included.
    private func center(scale: CGFloat) -> CGPoint {
        CGPoint(
            x: point.x,
            y: point.y - (Self.height / 2 + 30) / scale
        )
    }

    private var glass: some View {
        VStack(spacing: Self.hexSpacing) {
            ZStack {
                magnifiedPhoto
                pixelGrid
                sampledCell
            }
            .frame(width: Self.diameter, height: Self.diameter)
            .background(.black)
            .clipShape(Circle())
            // The rim carries the sampled color, so the answer is readable
            // without looking away from the pixels.
            .overlay {
                Circle().strokeBorder(readout?.color ?? DataColors.unreadSample, lineWidth: 3)
            }
            .overlay {
                Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 5, y: 2)

            Text(readout?.hex ?? "—")
                .font(EditorTheme.font(.tiny, weight: .semibold).monospaced())
                .foregroundStyle(.white)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(height: Self.hexHeight)
                .background(theme.overlayPill, in: Capsule()) // design-lint: allow hand-shape — hex tag under the loupe, drawn at zoom-independent size
        }
    }

    /// Layout points one photo pixel occupies on the un-zoomed stage, and the
    /// magnification that turns it into one cell of the glass.
    private var pixelSize: CGFloat {
        guard let cgImage = image.cgImage, cgImage.width > 0, imageRect.width > 0 else {
            return 1
        }
        return imageRect.width / CGFloat(cgImage.width)
    }

    private var cell: CGFloat { Self.diameter / Self.pixelsAcross }

    private var magnification: CGFloat { cell / pixelSize }

    /// The photo, scaled about the *centre of the pixel* under the finger rather
    /// than about the finger itself: the cell being read then sits square in the
    /// middle of the glass instead of straddling the crosshair.
    private var magnifiedPhoto: some View {
        let centre = CGPoint(
            x: imageRect.minX + (floor((anchor.x - imageRect.minX) / pixelSize) + 0.5) * pixelSize,
            y: imageRect.minY + (floor((anchor.y - imageRect.minY) / pixelSize) + 0.5) * pixelSize
        )
        return Image(uiImage: image)
            .resizable()
            // Nearest-neighbour: a pixel loupe that smooths its pixels is a
            // blur, and the cell under the crosshair has to be one flat colour.
            .interpolation(.none)
            .frame(
                width: imageRect.width * magnification,
                height: imageRect.height * magnification
            )
            .offset(
                x: (imageRect.midX - centre.x) * magnification,
                y: (imageRect.midY - centre.y) * magnification
            )
    }

    private var pixelGrid: some View {
        Canvas { context, size in
            let cellSize = cell
            guard cellSize >= 4 else { return }
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let steps = Int(ceil(size.width / cellSize / 2)) + 1
            var path = Path()
            for step in -steps...steps {
                let x = middle.x + (CGFloat(step) + 0.5) * cellSize
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                let y = middle.y + (CGFloat(step) + 0.5) * cellSize
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.16)), lineWidth: 0.5)
        }
        .frame(width: Self.diameter, height: Self.diameter)
    }

    /// The one cell the sample comes from — black under white so it reads on a
    /// pale pixel as well as a dark one.
    private var sampledCell: some View {
        ZStack {
            Rectangle().strokeBorder(.black.opacity(0.7), lineWidth: 3)
            Rectangle().strokeBorder(.white, lineWidth: 1.5)
        }
        .frame(width: cell, height: cell)
    }
}
