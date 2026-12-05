// iOS only, like `Theme`.
#if os(iOS)
import SwiftUI

/// A label set straight on a photo or a thumbnail — a file type, a
/// duration, a frame number, a zoom level, "Original", "Suggested". White on
/// the theme's `overlayPill` dark, so it reads on a bright sky as well as on
/// shadow, in whatever chrome the photo sits (D3). Read-only: a control on a
/// photo is a button, not this.
///
/// Three sizes, by what the label sits on:
/// - `.tag`: the file type in a corner of a thumbnail, the grid tile's tag
///   (mono 9 bold in a 4pt-radius box — `PhotoGridCollectionView` draws the
///   same in UIKit from the same colour).
/// - `.small`: a duration, count or number on a thumbnail (mono 10
///   semibold, capsule — the grid's video duration is the same in UIKit).
/// - `.regular`: a word on a photo shown large — a compare pane, the viewer
///   (footnote, capsule, 24pt tall).
///
/// `.tag` and `.small` are fixed sizes, the thumbnail exception to Dynamic
/// Type (DESIGN.md: a tile has no room to grow); `.regular` scales.
///
/// The editor's instruction and Before/After pills are `EditorPillLabel`: a
/// 28pt glass notice with an active state, a different thing from a tag.
struct PhotoOverlayPill: View {
    enum Size {
        case tag, small, regular
    }

    @Environment(\.theme) private var theme
    private let title: Text
    private let systemImage: String?
    private let size: Size

    init(_ title: Text, systemImage: String? = nil, size: Size = .regular) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
    }

    init(_ title: String, systemImage: String? = nil, size: Size = .regular) {
        self.init(Text(verbatim: title), systemImage: systemImage, size: size)
    }

    var body: some View {
        HStack(spacing: size == .regular ? AppTheme.Spacing.xs : AppTheme.Spacing.xs / 2) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            title
        }
        .font(font)
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .truncationMode(.tail)
        // A word on a narrow tile shrinks a little before it truncates.
        .minimumScaleFactor(size == .regular ? 0.8 : 1)
        .padding(.horizontal, horizontalInset)
        // Half a step, as `StatusBadge`: the box hugs the line.
        .padding(.vertical, size == .regular ? 0 : AppTheme.Spacing.xs / 2)
        .frame(minHeight: size == .regular ? PhotoOverlayPillMetrics.regularHeight : nil)
        .background(theme.overlayPill, in: shape)
    }

    private var font: Font {
        switch size {
        case .tag: .system(size: 9, weight: .bold, design: .monospaced)
        case .small: .system(size: 10, weight: .semibold, design: .monospaced)
        case .regular: .footnote.weight(.semibold)
        }
    }

    private var horizontalInset: CGFloat {
        switch size {
        case .tag, .small: AppTheme.Spacing.xs
        case .regular: AppTheme.Spacing.sm
        }
    }

    private var shape: AnyShape {
        size == .tag
            ? AnyShape(RoundedRectangle(cornerRadius: PhotoOverlayPillMetrics.tagRadius, style: .continuous))
            : AnyShape(Capsule())
    }
}

enum PhotoOverlayPillMetrics {
    /// A `.regular` pill's height: a footnote line with room around it.
    static let regularHeight: CGFloat = 24
    /// The file-type tag's corners, as the grid tile draws them.
    static let tagRadius: CGFloat = 4
}
#endif
