import ShotDexKit
import SwiftUI

/// Image › Create › Markup and the viewer's Markup (boards `MAC_Markup`,
/// `MAC_MarkupText`, FS-05): text, shapes, pictures and magnifiers on one
/// photo. Always dark.
struct MacMarkupPage: View {
    let session: MacMarkupSession
    /// Markup closes; with what was saved, if anything.
    let close: (MarkupModel.Saved?) -> Void

    @State private var showsInspector = true
    @State private var isSaveShown = false
    @State private var asksDiscard = false
    @State private var typing: Set<MacMarkupField> = []
    @State private var textFocus = 0
    @State private var stageFocus = 0
    @State private var saved: MarkupModel.Saved?

    private var model: MarkupModel { session.model }
    /// A text field has the keys: ⌘Z, Esc and Delete are its own.
    private var isTyping: Bool { !typing.isEmpty }

    var body: some View {
        HStack(spacing: 0) {
            MacMarkupStage(model: model, textFocus: $textFocus, stageFocus: stageFocus)
            if showsInspector {
                Rectangle().fill(MacTheme.Editor.hairline).frame(width: 1)
                MacMarkupInspector(model: model, textFocus: $textFocus, stageFocus: $stageFocus, typing: $typing)
            }
        }
        .background(MacTheme.Editor.background)
        .preferredColorScheme(.dark)
        .tint(MacTheme.Editor.label)
        .navigationTitle(String(localized: "Markup", comment: "Mac Markup: the page title"))
        .navigationSubtitle(session.subtitle)
        .toolbar { toolbar }
        .task { await model.load() }
        .onAppear { session.isShown(true) }
        .onDisappear {
            session.isShown(false)
            model.close()
        }
        // The window does not close over unsaved layers (FS-05.05 AC-97).
        .windowDismissBehavior(session.holdsThePage ? .disabled : .automatic)
        .sheet(isPresented: $isSaveShown, onDismiss: { if let saved { close(saved) } }) {
            MacMarkupSaveSheet(session: session) { saved = $0 }
        }
        // Esc wherever the keys are: the picked layer is let go, else the page is left. Delete removes it.
        .background {
            if !isSaveShown && !asksDiscard && !isTyping {
                Button("") { if model.selectedLayerID != nil { model.select(nil) } else { leave() } }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                if let id = model.selectedLayerID {
                    Button("") { model.delete(id) }
                        // keymap: ⌫ removes the picked layer (Undo brings it back); off while a field is typed in.
                        .keyboardShortcut(.delete, modifiers: [])
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
            }
        }
        .confirmationDialog(String(localized: "Discard changes?"), isPresented: $asksDiscard) {
            Button(String(localized: "Discard Changes", comment: "Markup: close without saving"), role: .destructive) { close(nil) }
            Button(String(localized: "Keep Editing"), role: .cancel) {}
        }
        // A picture that would not draw; what a save says is the sheet's.
        .alert(String(localized: "Markup", comment: "Mac Markup: the page title"),
               isPresented: Binding(get: { model.errorMessage != nil && !isSaveShown }, set: { if !$0 { model.errorMessage = nil } })) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(verbatim: model.errorMessage ?? "")
        }
        .alert(model.loadFailure?.title ?? "", isPresented: Binding(get: { model.loadFailure != nil }, set: { _ in })) {
            Button(String(localized: "OK"), role: .cancel) { close(nil) }
        } message: {
            Text(verbatim: model.loadFailure?.message ?? "")
        }
    }

    private func leave() {
        if model.hasChanges { asksDiscard = true } else { close(nil) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button(action: leave) { Label(MacCommand.back.title, systemImage: "chevron.left") }
                .macKey(.back)
                .help(String(localized: "Back (⌘[ or Esc)", comment: "Mac Collage toolbar"))
                .accessibilityIdentifier("markup.back")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            ControlGroup {
                Button(action: model.undo) { Label(MacCommand.undo.title, systemImage: "arrow.uturn.backward") }
                    .keyboardShortcut(isTyping ? nil : MacCommand.undo.key?.keyboardShortcut)
                    .disabled(!model.canUndo)
                    .accessibilityIdentifier("markup.undo")
                Button(action: model.redo) { Label(MacCommand.redo.title, systemImage: "arrow.uturn.forward") }
                    .keyboardShortcut(isTyping ? nil : MacCommand.redo.key?.keyboardShortcut)
                    .disabled(!model.canRedo)
                    .accessibilityIdentifier("markup.redo")
            }
            Button { showsInspector.toggle() } label: {
                Label(MacCommand.toggleInspector.title(shown: showsInspector), systemImage: "sidebar.right")
            }
            .macKey(.toggleInspector)
            .help(MacCommand.toggleInspector.help(shown: showsInspector))
            .accessibilityIdentifier("markup.inspector")
        }
        if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
        ToolbarItem(placement: .primaryAction) {
            Button { isSaveShown = true } label: {
                Text("Save…", comment: "Markup: opens the save sheet")
            }
            .macKey(MacPageKey.save)
            .buttonStyle(MacPushButtonStyle(isDefault: true, isToolbarCommand: true))
            .disabled(!model.hasChanges || model.isSaving)
            .accessibilityIdentifier("markup.save")
        }
    }
}
