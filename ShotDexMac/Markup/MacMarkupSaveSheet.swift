import ShotDexKit
import SwiftUI

/// Save Markup (board `MAC_MarkupSave`, FS-05.05 §4): a new photo first, the
/// photo itself second; a folder photo only gets a new file.
struct MacMarkupSaveSheet: View {
    let session: MacMarkupSession
    let saved: (MarkupModel.Saved) -> Void

    @Environment(MacDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKeys.markupFormat) private var format = PhotoOutputFormat.jpeg
    @State private var metadata = MetadataLevel.sharingDefault()
    /// Which button turns while it saves.
    @State private var isChangingPhoto = false
    @State private var unlockRequest: UnlockRequest?

    private static let menuWidth: CGFloat = 180
    private var model: MarkupModel { session.model }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Save Markup", comment: "Markup: title of the save sheet")
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: subtitle)
                .font(.system(size: 11)).foregroundStyle(MacTheme.Editor.secondaryText).lineLimit(1)
                .padding(.top, 2)
            VStack(spacing: 8) {
                row(String(localized: "Format", comment: "Markup save sheet: the file type")) {
                    MacEditorSegments(options: [PhotoOutputFormat.jpeg, .heic], selection: $format, id: "markup.save") { $0 == .heic ? "HEIC" : "JPEG" }
                }
                row(String(localized: "Metadata", comment: "Markup save sheet: how much of the photo's data the copy keeps")) {
                    MacMarkupPopup(value: metadata, label: String(localized: "Metadata", comment: "Markup save sheet: how much of the photo's data the copy keeps"),
                                   options: MetadataLevel.allCases, title: { String(localized: $0.title) }) { metadata = $0 }
                        .accessibilityIdentifier("markup.save.metadata")
                }
            }
            .padding(.top, 14)
            VStack(alignment: .leading, spacing: 10) {
                explained(Text("Save as Copy", comment: "Markup: save a new photo"), copyNote)
                if model.canChangePhoto {
                    explained(Text("Save Changes", comment: "Markup: change the photo itself"),
                              Text("Changes this photo. Photos keeps the original, so you can revert it any time.",
                                   comment: "Markup save sheet: what Save Changes does"))
                }
            }
            .padding(.top, 18)
            HStack(spacing: 8) {
                Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) { dismiss() }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("markup.save.cancel")
                Spacer()
                if model.canChangePhoto {
                    Button { save(changesPhoto: true) } label: {
                        label(Text("Save Changes", comment: "Markup: change the photo itself"), isBusy: model.isSaving && isChangingPhoto)
                    }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    .accessibilityIdentifier("markup.save.changes")
                }
                Button { save(changesPhoto: false) } label: {
                    label(Text("Save as Copy", comment: "Markup: save a new photo"), isBusy: model.isSaving && !isChangingPhoto)
                }
                .buttonStyle(MacPushButtonStyle(isDefault: true))
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("markup.save.copy")
            }
            .padding(.top, 30)
        }
        .disabled(model.isSaving)
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(width: 480)
        .foregroundStyle(MacTheme.Editor.label)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(model.isSaving)
        .macUnlockSheet(item: $unlockRequest, access: dependencies.access)
        .alert(String(localized: "Couldn't Save Markup", comment: "Markup: alert title, saving failed"),
               isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(verbatim: model.errorMessage ?? "")
        }
    }

    /// "DSCF4127.RAF · Photos Library · 2 layers".
    private var subtitle: String {
        [session.details.fileName, session.sourceName,
         String(localized: "\(model.recipe.overlays.count) layers", comment: "Markup save sheet: how many layers are on the photo")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func save(changesPhoto: Bool) {
        isChangingPhoto = changesPhoto
        let format = format, metadata = metadata
        Task {
            await dependencies.access.runPaid(.markupSave, present: { unlockRequest = $0 }) {
                guard let result = changesPhoto ? await model.saveChanges() : await model.saveCopy(format: format, metadata: metadata) else { return }
                dismiss()
                saved(result)
            }
        }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: 13)).frame(width: 90, alignment: .leading).accessibilityHidden(true)
            control().frame(width: Self.menuWidth, height: 28)
            Spacer(minLength: 0)
        }
    }

    private func explained(_ title: Text, _ text: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            title.font(.system(size: 13, weight: .semibold))
            text.font(.system(size: 11)).foregroundStyle(MacTheme.Editor.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func label(_ title: Text, isBusy: Bool) -> some View {
        title.opacity(isBusy ? 0 : 1).overlay { if isBusy { ProgressView().controlSize(.small) } }
    }

    private var copyNote: Text {
        model.isInPhotos
            ? Text("A new photo in Photos, dated and placed like this one. A Live Photo is saved as a still.", comment: "Markup save sheet: what Save as Copy does")
            : Text("A new file next to the original. The original is not changed.", comment: "Markup save sheet, folder photo: what Save as Copy does")
    }
}
