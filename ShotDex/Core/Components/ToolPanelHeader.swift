import SwiftUI

// iOS only, like `ToolCellLabel`: `EditorTheme` is not in the Mac target.
#if os(iOS)

/// The head of a tier-D tool panel: the tool's glyph on a small tile, its
/// name, an optional scope that opens something (the editor's "Light ▾" group
/// index), and trailing actions. Video Studio's Look panel was drawn this way
/// first; the photo editor's phone panel takes the same head (editor-look D2,
/// 2026-12-12) so the two editors read as one app.
struct ToolPanelHeader<Trailing: View>: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let title: String
    /// The scope beside the name; nil draws none.
    var scope: String?
    /// The scope's chevron points up while what it opens is open.
    var isScopeOpen = false
    /// A tap on the scope; nil draws it as plain text.
    var onScope: (() -> Void)?
    var scopeAccessibilityLabel: String?
    var scopeAccessibilityHint: String?
    @ViewBuilder var trailing: () -> Trailing

    /// The glyph tile: drawn smaller than a tool cell's, so the head reads as
    /// a label of the panel, not another button.
    static var tileSide: CGFloat { 24 }

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            RoundedRectangle.app(AppTheme.Radius.sm)
                .fill(theme.tools.openCell)
                .frame(width: Self.tileSide, height: Self.tileSide)
                .overlay {
                    Image(systemName: systemImage)
                        .font(EditorTheme.font(.footnote, weight: .medium))
                        .foregroundStyle(Color.white)
                }
                .accessibilityHidden(true)
            Text(title)
                .font(EditorTheme.font(.callout, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if let scope {
                scopeView(scope)
            }
            Spacer(minLength: 0)
            trailing()
        }
    }

    @ViewBuilder
    private func scopeView(_ scope: String) -> some View {
        let label = HStack(spacing: AppTheme.Spacing.xs) {
            Text(scope)
                .font(EditorTheme.font(.footnote, weight: .medium))
                .lineLimit(1)
            if onScope != nil {
                Image(systemName: isScopeOpen ? "chevron.up" : "chevron.down")
                    .font(EditorTheme.font(.micro, weight: .bold))
            }
        }
        .foregroundStyle(theme.tools.secondaryText)

        if let onScope {
            Button(action: onScope) {
                label
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .frame(minHeight: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(scopeAccessibilityLabel ?? scope)
            .accessibilityHint(scopeAccessibilityHint ?? "")
        } else {
            label
        }
    }
}

extension ToolPanelHeader where Trailing == EmptyView {
    init(systemImage: String, title: String, scope: String? = nil,
         isScopeOpen: Bool = false, onScope: (() -> Void)? = nil,
         scopeAccessibilityLabel: String? = nil, scopeAccessibilityHint: String? = nil) {
        self.init(systemImage: systemImage, title: title, scope: scope,
                  isScopeOpen: isScopeOpen, onScope: onScope,
                  scopeAccessibilityLabel: scopeAccessibilityLabel,
                  scopeAccessibilityHint: scopeAccessibilityHint) { EmptyView() }
    }
}

#endif
