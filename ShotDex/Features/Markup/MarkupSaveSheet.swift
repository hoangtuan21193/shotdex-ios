import ShotDexKit
import SwiftUI

/// Save Markup (FS-05.05 §4): a new photo first, the photo itself second.
struct MarkupSaveSheet: View {
    enum Style { case sheet, card }

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKeys.markupFormat) private var format = PhotoOutputFormat.jpeg
    @State private var metadata = MetadataLevel.sharingDefault()
    /// Which button turns while it saves.
    @State private var isChangingPhoto = false

    let model: MarkupModel
    let style: Style
    /// The card's second line: file, where it is, how many layers.
    let subtitle: String
    let saveCopy: (PhotoOutputFormat, MetadataLevel) -> Void
    let saveChanges: () -> Void

    var body: some View {
        Group {
            switch style {
            case .sheet: sheet
            case .card: card
            }
        }
        .tint(.white)
        .interactiveDismissDisabled(model.isSaving)
        .toolsColorScheme()
        .alert(
            Text("Couldn't Save Markup", comment: "Markup: alert title, saving failed"),
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: model.errorMessage ?? "")
        }
    }

    // MARK: Layouts

    private var sheet: some View {
        ScrollView {
            VStack(spacing: 0) {
                ZStack {
                    title.font(EditorTheme.font(.headline, weight: .bold))
                    HStack {
                        Button { dismiss() } label: {
                            IconDisc("xmark", side: AppTheme.Size.minTouch, font: EditorTheme.font(.subhead, weight: .medium), fill: theme.tools.chipIdle)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isSaving)
                        .accessibilityLabel(Text("Cancel"))
                        Spacer()
                    }
                    .padding(.leading, -AppTheme.Spacing.xs)
                }
                .padding(.top, MarkupSaveMetrics.sheetTop)
                options.padding(.top, AppTheme.Spacing.lg)
                copyButton(height: MarkupSaveMetrics.sheetButton).padding(.top, AppTheme.Spacing.lg)
                note(copyNote).padding(.top, AppTheme.Spacing.sm)
                if model.canChangePhoto {
                    changesButton(height: MarkupSaveMetrics.sheetButton).padding(.top, AppTheme.Spacing.xxl)
                    note(changesNote).padding(.top, AppTheme.Spacing.sm)
                }
            }
            .padding(.horizontal, AppTheme.Spacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(model.canChangePhoto ? MarkupSaveMetrics.sheetHeight : MarkupSaveMetrics.shortSheetHeight), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.tools.panelSolid)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            title.font(EditorTheme.font(.title, weight: .bold))
            Text(verbatim: subtitle)
                .font(EditorTheme.font(.body))
                .foregroundStyle(theme.tools.secondaryText)
                .lineLimit(1)
                .padding(.top, AppTheme.Spacing.xs / 2)
            options.padding(.top, AppTheme.Spacing.lg)
            VStack(alignment: .leading, spacing: 2) {
                explained(Text("Save as Copy"), copyNote)
                if model.canChangePhoto {
                    explained(Text("Save Changes"), changesNote).padding(.top, AppTheme.Spacing.md)
                }
            }
            .padding(.top, AppTheme.Spacing.lg)
            Spacer(minLength: AppTheme.Spacing.lg)
            HStack(spacing: AppTheme.Spacing.sm + 2) {
                Button { dismiss() } label: {
                    label(Text("Cancel"), isBusy: false, height: AppTheme.Size.minTouch, isMain: false)
                }
                .buttonStyle(.plain)
                .disabled(model.isSaving)
                .frame(width: MarkupSaveMetrics.cancelWidth)
                .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                if model.canChangePhoto {
                    changesButton(height: AppTheme.Size.minTouch).frame(width: MarkupSaveMetrics.changesWidth)
                }
                copyButton(height: AppTheme.Size.minTouch)
                    .frame(width: MarkupSaveMetrics.copyWidth)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, AppTheme.Spacing.xxl)
        .padding(.top, AppTheme.Spacing.xl)
        .padding(.bottom, AppTheme.Spacing.lg)
        .presentationBackground(theme.tools.panelSolid)
    }

    // MARK: Pieces

    private var menuWidth: CGFloat { style == .sheet ? MarkupSaveMetrics.sheetMenuWidth : MarkupSaveMetrics.menuWidth }

    private var title: some View {
        Text("Save Markup", comment: "Markup: title of the save sheet")
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }

    private var options: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Format", comment: "Markup save sheet: the file type").accessibilityHidden(true)
                Spacer()
                ToolSegmented(
                    items: [(PhotoOutputFormat.jpeg, "JPEG", "markup.save.jpeg"), (.heic, "HEIC", "markup.save.heic")],
                    selection: $format, label: Text("Format", comment: "Markup save sheet: the file type"), labelStep: .callout
                )
                .frame(width: menuWidth)
            }
            .frame(height: AppTheme.Size.minTouch)
            HStack {
                Text("Metadata", comment: "Markup save sheet: how much of the photo's data the copy keeps").accessibilityHidden(true)
                Spacer()
                Menu {
                    Picker(selection: $metadata) {
                        ForEach(MetadataLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: { EmptyView() }
                } label: {
                    HStack(spacing: AppTheme.Spacing.xs) {
                        Text(metadata.title)
                        MenuChevron(.tool, compact: true)
                    }
                    .foregroundStyle(theme.tools.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: menuWidth, height: AppTheme.Size.minTouch, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Metadata, \(String(localized: metadata.title))", comment: "Markup save sheet, VoiceOver: how much of the photo's data the copy keeps"))
            }
            .padding(.top, style == .sheet ? AppTheme.Spacing.md : AppTheme.Spacing.sm)
            Hairline(.toolRule).padding(.top, style == .sheet ? AppTheme.Spacing.sm : AppTheme.Spacing.xs)
        }
        .font(EditorTheme.font(.button, weight: .medium))
        .foregroundStyle(.white)
        .disabled(model.isSaving)
    }

    private func copyButton(height: CGFloat) -> some View {
        Button {
            isChangingPhoto = false
            saveCopy(format, metadata)
        } label: {
            label(Text("Save as Copy"), isBusy: model.isSaving && !isChangingPhoto, height: height, isMain: true)
        }
        .buttonStyle(.plain)
        .disabled(model.isSaving)
        .accessibilityLabel(Text("Save as Copy", comment: "Markup: save a new photo"))
        .accessibilityValue(model.isSaving && !isChangingPhoto ? Text("Saving", comment: "VoiceOver: the button's work is running") : Text(verbatim: ""))
    }

    private func changesButton(height: CGFloat) -> some View {
        Button {
            isChangingPhoto = true
            saveChanges()
        } label: {
            label(Text("Save Changes"), isBusy: model.isSaving && isChangingPhoto, height: height, isMain: false)
        }
        .buttonStyle(.plain)
        .disabled(model.isSaving)
        .accessibilityLabel(Text("Save Changes", comment: "Markup: change the photo itself"))
        .accessibilityValue(model.isSaving && isChangingPhoto ? Text("Saving", comment: "VoiceOver: the button's work is running") : Text(verbatim: ""))
    }

    private func label(_ title: Text, isBusy: Bool, height: CGFloat, isMain: Bool) -> some View {
        Group {
            if isBusy {
                ProgressView().tint(isMain ? theme.onAccentFill : .white)
            } else {
                title
            }
        }
        .font(EditorTheme.font(style == .sheet ? .headline : .button, weight: .semibold))
        .foregroundStyle(isMain ? theme.onAccentFill : .white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(isMain ? theme.accentFill : theme.tools.chipSelected,
                    in: RoundedRectangle.app(style == .sheet ? height / 2 : AppTheme.Radius.md))
        .opacity(model.isSaving && !isBusy ? EditorTheme.rowDisabled : 1)
        .contentShape(Rectangle())
    }

    private func note(_ text: Text) -> some View {
        text
            .font(EditorTheme.font(.footnote))
            .foregroundStyle(theme.tools.secondaryText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private func explained(_ title: Text, _ text: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            title.font(EditorTheme.font(.button, weight: .semibold)).foregroundStyle(.white)
            text.font(EditorTheme.font(.body)).foregroundStyle(theme.tools.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var copyNote: Text {
        model.origin.asset == nil
            ? Text("A new file next to the original. The original is not changed.", comment: "Markup save sheet, folder photo: what Save as Copy does")
            : Text("A new photo in Photos, dated and placed like this one. A Live Photo is saved as a still.", comment: "Markup save sheet: what Save as Copy does")
    }

    private var changesNote: Text {
        Text("Changes this photo. Photos keeps the original, so you can revert it any time.", comment: "Markup save sheet: what Save Changes does")
    }
}

enum MarkupSaveMetrics {
    /// Over the home indicator, which the system adds.
    static let sheetHeight: CGFloat = 410
    static let shortSheetHeight: CGFloat = 320
    static let sheetTop: CGFloat = 18
    static let sheetButton: CGFloat = 50
    static let menuWidth: CGFloat = 190
    /// iOS 26 draws a floating sheet a little smaller than it lays it out.
    static let sheetMenuWidth: CGFloat = 198
    static let cancelWidth: CGFloat = 92
    static let changesWidth: CGFloat = 136
    static let copyWidth: CGFloat = 142
    static let padCard = CGSize(width: 600, height: 404)
    static let duoCard = CGSize(width: 560, height: 404)
}

extension View {
    /// A card in the middle of the display, or a sheet from the bottom.
    @ViewBuilder
    func markupCard(_ size: CGSize?) -> some View {
        if let size {
            if #available(iOS 18.0, *) {
                frame(width: size.width, height: size.height).presentationSizing(.fitted)
            } else {
                frame(maxWidth: size.width).frame(height: size.height)
            }
        } else {
            self
        }
    }
}
