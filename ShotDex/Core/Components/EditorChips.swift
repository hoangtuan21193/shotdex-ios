import SwiftUI

// iOS only: tier-D panel chips.
#if os(iOS)
import UIKit

/// The editor's one chip. Inside the photo editor (`editorUsesPanelStyle`,
/// FS-03.12 §4) it is 30pt, white text, white 20% when selected and 6% otherwise —
/// no accent, no border. Everywhere else (Collage, Video Studio, the other tools)
/// it keeps the 28pt accent chip those screens were built with.
struct EditorChipButtonStyle: ButtonStyle {
    let isSelected: Bool
    /// Equal-width chips in a strip give the title the room instead: at 88pt a
    /// four-chip strip cannot also spend 16pt on padding ("Highlights" clipped).
    var horizontalPadding = EditorStripLayout.chipHorizontalPadding

    func makeBody(configuration: Configuration) -> some View {
        EditorChipBody(configuration: configuration, isSelected: isSelected, horizontalPadding: horizontalPadding)
    }
}

private struct EditorChipBody: View {
    @Environment(\.theme) private var theme
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    let horizontalPadding: CGFloat
    @Environment(\.editorUsesPanelStyle) private var usesPanelStyle
    @Environment(\.editorUsesNeutralSelection) private var usesNeutralSelection

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous)
        if usesPanelStyle {
            configuration.label
                .font(isSelected ? EditorTheme.chipLabelSelected : EditorTheme.chipLabel)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(EditorLayoutMetrics.editorPanelRowMinimumScale)
                .padding(.horizontal, horizontalPadding)
                .frame(height: EditorStripLayout.chipHeight)
                .background(isSelected ? theme.tools.chipSelected : theme.tools.chipIdle, in: shape)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .minimumHitTarget(drawnHeight: EditorStripLayout.chipHeight)
        } else {
            // Selected: accent in the older tier-D tools; white with black
            // text in Video Studio, like its Speed chips (user 2026-11-26).
            configuration.label
                .font(EditorTheme.font(.footnote, weight: .medium))
                .foregroundStyle(isSelected ? (usesNeutralSelection ? .black : .white) : theme.tools.secondaryText)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .frame(height: 28)
                .background(
                    isSelected
                        ? (usesNeutralSelection ? Color.white : theme.accent)
                        : theme.tools.control.opacity(configuration.isPressed ? 0.6 : 1),
                    in: shape
                )
                .minimumHitTarget(drawnHeight: 28)
        }
    }
}

/// A chip's content: an SF Symbol at 15pt (or an 8pt colour dot) and the title,
/// 4pt apart.
struct EditorPanelChipLabel: View {
    let title: String
    var systemImage: String?
    var dot: Color?
    /// Cleared by the strip for all its chips at once (`EditorStripLayout.showsIcons`).
    var showsIcon = true

    var body: some View {
        HStack(spacing: EditorStripLayout.chipIconSpacing) {
            if showsIcon, let systemImage {
                Image(systemName: systemImage)
                    .font(EditorTheme.font(.subhead, weight: .regular))
            } else if showsIcon, let dot {
                Circle().fill(dot).frame(width: 8, height: 8)
            }
            Text(title).lineLimit(1)
        }
    }

    /// The title's width at the selected (widest) weight.
    var titleWidth: CGFloat {
        let font = UIFont.systemFont(ofSize: EditorTheme.Step.body.rawValue, weight: .semibold)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width)
    }
}

/// A row of chips on the panel's grid: equal widths up to five, a horizontal
/// scroll past that (`EditorStripLayout`). One implementation for every target
/// strip — Curve channels, Grade regions, Presets sources, Crop ratios.
struct EditorPanelChipStrip<Item: Identifiable>: View {
    let items: [Item]
    let isSelected: (Item) -> Bool
    let label: (Item) -> EditorPanelChipLabel
    let accessibilityName: (Item) -> String
    let onSelect: (Item) -> Void
    @State private var width: CGFloat = 0

    var body: some View {
        if EditorStripLayout.sharesWidth(itemCount: items.count, kind: .text) {
            HStack(spacing: EditorStripLayout.chipSpacing) {
                ForEach(items) { item in chip(item).frame(maxWidth: .infinity) }
            }
            .padding(.horizontal, EditorStripLayout.horizontalInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: EditorStripLayout.chipSpacing) {
                        ForEach(items) { item in chip(item).id(item.id) }
                    }
                    .padding(.horizontal, EditorStripLayout.horizontalInset)
                    .frame(maxHeight: .infinity)
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    if let selected = items.first(where: isSelected) {
                        proxy.scrollTo(selected.id, anchor: .center)
                    }
                }
            }
        }
    }

    private func chip(_ item: Item) -> some View {
        let selected = isSelected(item)
        let sharesWidth = EditorStripLayout.sharesWidth(itemCount: items.count, kind: .text)
        var chipLabel = label(item)
        chipLabel.showsIcon = !sharesWidth || width == 0 || EditorStripLayout.showsIcons(
            titleWidths: items.map { label($0).titleWidth },
            in: width
        )
        return Button {
            onSelect(item)
        } label: {
            chipLabel
                .frame(maxWidth: sharesWidth ? .infinity : nil)
        }
        .buttonStyle(EditorChipButtonStyle(
            isSelected: selected,
            horizontalPadding: sharesWidth ? EditorStripLayout.equalChipHorizontalPadding : EditorStripLayout.chipHorizontalPadding
        ))
        .accessibilityLabel(accessibilityName(item))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#endif
