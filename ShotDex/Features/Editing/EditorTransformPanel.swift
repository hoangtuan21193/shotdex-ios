import SwiftUI
import ShotDexKit

/// One section of the phone's Transform list (FS-03.13b §3). Geometry's
/// sliders come from the adjustment catalog and are drawn by the screen.
struct EditorTransformSectionView: View {
    @Environment(\.theme) private var theme
    @Bindable var controller: PhotoEditorController
    @Bindable var chrome: EditorChromeModel
    let section: EditorTransformSection

    /// Auto found nothing: said in the row for 3s, as Upright does — the
    /// editor's toast carries an Undo there would be nothing to undo for.
    @State private var autoNote: String?
    @State private var autoNoteTask: Task<Void, Never>?

    var body: some View {
        switch section {
        case .crop: cropRows
        // The phone list (phoneShown) has no Straighten section: its tool
        // and Auto live in Crop's action row.
        case .straighten: EmptyView()
        case .upright: EditorUprightRow(controller: controller, showsLabel: false)
        case .geometry: EmptyView()
        }
    }

    // MARK: Crop

    private var aspect: CropAspect { controller.recipe.crop.aspect }

    /// Every ratio as one scrolling row of chips, then the crop's actions as a
    /// row of glyph-over-label cells — Rotate, Flip, Straighten, Auto, Reset —
    /// the way Video Studio lays out a tool's actions (editor-look D4). Rotate
    /// and Flip left the photo for this row; Straighten's tool and Auto moved
    /// up from their own section, which the phone list no longer has.
    private var cropRows: some View {
        VStack(spacing: 0) {
            ratioRow
            actionRow
            straightenNotes
        }
        .animation(EditorTheme.animation, value: chrome.isStraightenToolOn)
        .animation(EditorTheme.animation, value: autoNote)
        .onDisappear { autoNoteTask?.cancel() }
    }

    private var ratioRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: EditorStripLayout.chipSpacing) {
                ForEach(EditorCropRatioRow.ordered) { option in
                    Button {
                        controller.chooseCropAspect(option, imageAspect: nil)
                    } label: {
                        Text(option.displayName)
                    }
                    .buttonStyle(EditorChipButtonStyle(isSelected: aspect == option))
                    .accessibilityAddTraits(aspect == option ? .isSelected : [])
                }
            }
            .padding(.horizontal, AppTheme.Spacing.lg)
        }
        .frame(height: EditorLayoutMetrics.editorPanelRowHeight)
    }

    private var actionRow: some View {
        HStack(spacing: 0) {
            actionCell("Rotate", icon: "rotate.right", accessibilityLabel: "Rotate 90°") {
                controller.rotate()
            }
            actionCell("Flip", icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                       accessibilityLabel: "Flip horizontal") {
                controller.flip()
            }
            actionCell("Straighten", icon: "ruler", accessibilityLabel: "Straighten Tool",
                       isOn: chrome.isStraightenToolOn) {
                chrome.isStraightenToolOn.toggle()
            }
            actionCell("Auto", icon: "wand.and.stars", accessibilityLabel: "Auto Straighten") {
                showAutoNote(controller.autoStraighten() ? nil : "No straight lines to work from")
            }
            actionCell("Reset", icon: "arrow.counterclockwise", accessibilityLabel: "Reset Crop",
                       isEnabled: controller.recipe.crop != .identity) {
                controller.resetCrop()
            }
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .frame(height: EditorLayoutMetrics.editorActionRowHeight)
    }

    private func actionCell(
        _ title: String,
        icon: String,
        accessibilityLabel: String,
        isOn: Bool = false,
        isEnabled: Bool = true,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            ToolCellLabel(
                systemImage: icon,
                title: title,
                state: !isEnabled ? .disabled : (isOn ? .open : .idle)
            )
            .padding(.horizontal, AppTheme.Spacing.xs)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Auto's "found nothing", and the Straighten tool's how-to while it is on.
    @ViewBuilder
    private var straightenNotes: some View {
        if let autoNote {
            Text(autoNote)
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.panelHint)
                .padding(.horizontal, AppTheme.Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: EditorLayoutMetrics.editorPanelRowHeight)
        }
        if chrome.isStraightenToolOn {
            Text("Drag a line along something that should be level, like the horizon or a table edge.")
                .font(EditorTheme.rowLabel)
                .foregroundStyle(theme.tools.panelHint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppTheme.Spacing.lg)
                .padding(.vertical, AppTheme.Spacing.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func showAutoNote(_ message: String?) {
        autoNoteTask?.cancel()
        autoNote = message
        guard message != nil else { return }
        autoNoteTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            autoNote = nil
        }
    }
}
