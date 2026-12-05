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
        case .straighten: straightenRows
        case .upright: EditorUprightRow(controller: controller, showsLabel: false)
        case .geometry: EmptyView()
        }
    }

    // MARK: Crop

    private var aspect: CropAspect { controller.recipe.crop.aspect }

    /// Original · Free · 1:1 · 4:5 · More…, equal widths; then Reset in the
    /// first third — Rotate 90° and Flip are discs on the photo now
    /// (FS-03.17 §5 D11, board PH07).
    private var cropRows: some View {
        VStack(spacing: 0) {
            HStack(spacing: EditorStripLayout.chipSpacing) {
                ForEach(EditorCropRatioRow.chips) { option in
                    Button {
                        controller.chooseCropAspect(option, imageAspect: nil)
                    } label: {
                        Text(option.displayName).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(EditorChipButtonStyle(
                        isSelected: aspect == option,
                        horizontalPadding: EditorStripLayout.equalChipHorizontalPadding
                    ))
                    .accessibilityAddTraits(aspect == option ? .isSelected : [])
                }
                moreRatios
            }
            .padding(.horizontal, EditorStripLayout.horizontalInset)
            .frame(height: EditorLayoutMetrics.editorPanelRowHeight)

            HStack(spacing: EditorStripLayout.chipSpacing) {
                action("Reset", icon: "arrow.counterclockwise", isEnabled: controller.recipe.crop != .identity) {
                    controller.resetCrop()
                }
                Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
                Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
            }
            .padding(.horizontal, EditorStripLayout.horizontalInset)
            .frame(height: EditorLayoutMetrics.editorPanelRowHeight)
        }
    }

    /// The ratios the row has no chip for. Lit while one of them is the
    /// crop's, which the menu ticks.
    private var moreRatios: some View {
        let isMore = EditorCropRatioRow.more.contains(aspect)
        return Menu {
            ForEach(EditorCropRatioRow.more) { option in
                Button {
                    controller.chooseCropAspect(option, imageAspect: nil)
                } label: {
                    if aspect == option {
                        Label(option.displayName, systemImage: "checkmark")
                    } else {
                        Text(option.displayName)
                    }
                }
            }
        } label: {
            Text("More…").frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
        .buttonStyle(EditorChipButtonStyle(
            isSelected: isMore,
            horizontalPadding: EditorStripLayout.equalChipHorizontalPadding
        ))
        .accessibilityLabel(isMore ? "More ratios, \(aspect.displayName)" : "More ratios")
    }

    private func action(
        _ title: String,
        icon: String,
        isEnabled: Bool,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            EditorPanelChipLabel(title: title, systemImage: icon)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(EditorChipButtonStyle(isSelected: false))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : EditorTheme.rowDisabled)
        .accessibilityLabel(title)
    }

    // MARK: Straighten

    /// Straighten Tool and Auto; the tool's how-to while it is on. The angle
    /// itself is the ruler on the photo (FS-03.17 §5 D11).
    private var straightenRows: some View {
        VStack(spacing: 0) {
            HStack(spacing: EditorStripLayout.chipSpacing) {
                Button {
                    chrome.isStraightenToolOn.toggle()
                } label: {
                    EditorPanelChipLabel(title: "Straighten Tool", systemImage: "ruler")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(EditorChipButtonStyle(isSelected: chrome.isStraightenToolOn))
                .accessibilityAddTraits(chrome.isStraightenToolOn ? .isSelected : [])
                Button {
                    showAutoNote(controller.autoStraighten() ? nil : "No straight lines to work from")
                } label: {
                    EditorPanelChipLabel(title: "Auto", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(EditorChipButtonStyle(isSelected: false))
                .accessibilityLabel("Auto Straighten")
            }
            .padding(.horizontal, EditorStripLayout.horizontalInset)
            .frame(height: EditorLayoutMetrics.editorPanelRowHeight)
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
        .animation(EditorTheme.animation, value: chrome.isStraightenToolOn)
        .animation(EditorTheme.animation, value: autoNote)
        .onDisappear { autoNoteTask?.cancel() }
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
