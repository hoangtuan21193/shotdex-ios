import AppKit
import ShotDexKit
import SwiftUI

/// The editor (board `MAC_Edit`, FS-18.03 §1): the photo on a dark canvas,
/// the inspector of 320 on the right, the filmstrip under it. Always dark,
/// chrome included (D10); the accent only on what commits.
struct MacEditorPage: View {
    @Environment(MacDependencies.self) private var dependencies
    @Bindable var model: MacEditorModel
    @Binding var showsInspector: Bool
    @Binding var zoom: MacViewerZoom
    @Binding var asksRevert: Bool
    /// The window is under 1100pt (FS-18.01 §4, AC-4): tools as icons, the
    /// inspector over the photo's right edge — the photo keeps its width.
    var isCompact = false
    /// ◀ and Esc: back to the viewer on the photo open.
    let close: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if model.showsPresets {
                MacEditorPresetsPanel(model: model)
                Divider()
            }
            VStack(spacing: 0) {
                MacEditorCanvas(model: model, zoom: zoom)
                    // A tool that works on the photo (Crop's handles, a mask brush, a heal
                    // spot, a stroke, the eyedropper) needs all of it: the photo then fits
                    // beside the overlaid inspector. Adjust keeps the photo's width (AC-4).
                    .padding(.trailing, photoFitsBesideInspector ? MacEditorMetrics.inspectorWidth : 0)
                    // The inspector lies over the canvas only: the filmstrip and its
                    // "12 of 226" stay whole under it.
                    .overlay(alignment: .trailing) {
                        if showsInspector && isCompact {
                            HStack(spacing: 0) {
                                Divider()
                                inspector
                            }
                            .background(MacTheme.Editor.inspector)
                            .shadow(color: MacTheme.Editor.overlayShadow, radius: MacTheme.Editor.overlayShadowRadius)
                        }
                    }
                MacEditorFilmstrip(model: model)
            }
            if showsInspector && !isCompact {
                Divider()
                inspector
            }
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        // Popups and switches stay neutral here; the accent is for what commits (D10).
        .tint(MacTheme.Editor.label)
        .navigationTitle(model.details.fileName)
        .navigationSubtitle(MacEditorWords.subtitle(model))
        // The page's own toolbar: the window's is the grid's, not drawn while the editor is up.
        .toolbar {
            MacEditorToolbar(model: model, showsInspector: $showsInspector, zoom: $zoom, close: close, asksRevert: $asksRevert,
                             isCompact: isCompact)
        }
        // In Crop, Esc puts the frame down and go back to Adjust;
        // nothing is undone — ⌘Z is there for that.
        .sheet(isPresented: $model.asksSync) { MacEditorSyncSheet(model: model, isPresented: $model.asksSync) }
        .sheet(isPresented: $model.asksExport) { MacEditorExportSheet(model: model, isPresented: $model.asksExport) }
        // FS-27 §5 (row 29f): the Unlock sheet for Done, Sync and Not Saved;
        // the session keeps an allowed state; the pill once.
        .macUnlockSheet(item: $model.unlockRequest, access: dependencies.access)
        // Closed without buying: the leave the alert asked for is not kept for later.
        .onChange(of: model.unlockRequest == nil) { _, closed in if closed { model.pendingHeldLeave = nil } }
        .onChange(of: dependencies.access.state, initial: true) { _, state in model.accessChanged(state) }
        .alert(MacHeldEditsCopy.title, isPresented: $model.asksDiscardHeld) {
            Button(MacHeldEditsCopy.discard, role: .destructive) { model.discardHeldAndLeave() }
            Button(MacHeldEditsCopy.unlock) { model.unlockToSave(thenLeave: true) }
            Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) { model.pendingHeldLeave = nil }
        } message: {
            Text(verbatim: MacHeldEditsCopy.message)
        }
        .onExitCommand {
            if model.isPickingColor { model.isPickingColor = false } else if !model.syncTargets.isEmpty { model.syncTargets = [] }
            else if model.tool != .adjust { model.tool = .adjust } else { leave() }
        }
        // Esc wherever the keys are (a checkbox, a value field just typed in, a
        // menu just closed): the eyedropper goes away, Crop gives way to Adjust,
        // and from Adjust the editor is left (Done first for a Photos picture).
        .background {
            if !model.asksSync && !model.asksExport {
                Button("") {
                    if model.isPickingColor { model.isPickingColor = false } else if !model.syncTargets.isEmpty { model.syncTargets = [] }
                    else if model.tool != .adjust { model.tool = .adjust } else { leave() }
                }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        // Delete / ⌘⌫ removes the picked spot while healing (undoable; text fields keep their own Delete).
        .onDeleteCommand {
            if model.tool == .heal { model.deleteSelectedSpot() } else if model.tool == .mask { model.deleteSelectedMaskPart() }
        }
        // Its toolbar's buttons as menu rows (AC-17): Save and Export…, Copy/Paste Edits, Image › Editor ▸ …
        .focusedSceneValue(\.macEditor, MacEditorTarget(model: model, showsInspector: $showsInspector, zoom: $zoom,
                                                         asksRevert: $asksRevert, back: leave, clipboard: dependencies.editClipboard))
        .task { model.open() }
        // The frame is drawn over the fitted photo.
        .onChange(of: model.tool) { _, tool in if tool == .crop { zoom = .fit } }
        .onDisappear {
            model.flushSave()
            // The window closed under a Photos picture: its edit goes to Photos all the same.
            model.doneOnClose()
        }
        // ⌘Q with an edit not written yet: written before the app goes.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.flushNow() }
    }

    /// Narrow, inspector open, and a tool that clicks on the photo.
    private var photoFitsBesideInspector: Bool {
        MacCompactLayout.editorPhotoFitsBesideInspector(isCompact: isCompact, showsInspector: showsInspector,
                                                         toolWorksOnPhoto: model.tool != .adjust || model.isPickingColor)
    }

    private var inspector: some View {
        MacEditorInspector(model: model)
            .frame(width: MacEditorMetrics.inspectorWidth)
            .accessibilityIdentifier("editor.inspectorPanel")
    }

    /// ◀ and Esc: a Photos picture is written first (Done); a failed write stays here with the reason.
    private func leave() {
        model.leaveAfterDone { [close, model] in close(model.currentId) }
    }
}

// MARK: - Toolbar

/// A key with no modifier (`\`) on a control: AppKit hands key equivalents to
/// the window before the field being typed in, so a bare key would toggle the
/// control instead of typing its character. While a text view has the keys,
/// the character goes to it and the control stays as it was. A click is never
/// typing, even with a field focused (a toolbar button does not take focus).
enum MacBareKey {
    /// The press is a key and a text view (a field's editor) has the keys.
    static func isTyping(_ event: NSEvent?, firstResponder: NSResponder?) -> Bool {
        event?.type == .keyDown && firstResponder is NSTextView
    }

    /// Types `key`'s character into the field being typed in; false (nothing
    /// typed) when no field has the keys or `key` has modifiers.
    @MainActor
    static func forwardIfTyping(_ key: VideoShortcut.Key) -> Bool {
        forward(key, into: NSApp.keyWindow?.firstResponder, event: NSApp.currentEvent)
    }

    /// `forwardIfTyping` without the app: `responder` has the keys, `event` is the press.
    /// A field mid-composition (an input method's marked text) or one that
    /// cannot be typed into is left alone (the toggle answers instead).
    @MainActor
    static func forward(_ key: VideoShortcut.Key, into responder: NSResponder?, event: NSEvent?) -> Bool {
        guard key.isBare, case .character(let character) = key.input,
              isTyping(event, firstResponder: responder),
              let text = responder as? NSTextView, text.isEditable, !text.hasMarkedText() else { return false }
        text.insertText(String(character), replacementRange: text.selectedRange())
        return true
    }
}

/// Sidebar · ◀ ▶ · title | Adjust · Crop · Mask · Heal · Markup | Undo ·
/// Redo · Before and After · Fit ▾ · Export · inspector · ✓ Edited · Saved ·
/// Revert to Original… (board `MAC_Edit`).
struct MacEditorToolbar: ToolbarContent {
    @Bindable var model: MacEditorModel
    @Binding var showsInspector: Bool
    @Binding var zoom: MacViewerZoom
    let close: (String) -> Void
    @Binding var asksRevert: Bool
    /// Under 1100pt the five tools are icons with their names as tooltips.
    var isCompact = false

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            // A plain button, not a toggle: an on toggle in the toolbar draws in the accent, kept for what commits.
            // View › Show Sidebar ⌃⌘S (`EditorShortcut`, as on the iPad) — not ⌥⌘P, Start Culling Pass's (AC-18).
            Button { model.showsPresets.toggle() } label: {
                Label(MacCommand.toggleSidebar.title(shown: model.showsPresets), systemImage: "sidebar.left")
            }
            .help(String(localized: "Presets and History (\(EditorShortcut.toggleSidebar.keyLabel))", comment: "Mac editor toolbar: the left panel and its key"))
            .accessibilityIdentifier("editor.presets")
            // ⌘[ is Go › Back's (`MacGoCommands`).
            Button {
                model.leaveAfterDone { [close, model] in close(model.currentId) }
            } label: {
                Label(MacCommand.back.title, systemImage: "chevron.left")
            }
            .help(String(localized: "Back to the photo (\(MacCommand.back.keyLabel) or Esc)", comment: "Mac editor toolbar: leave the editor (Go › Back's key)"))
            .accessibilityIdentifier("editor.back")
        }
        ToolbarItem(placement: .principal) {
            MacEditorTools(model: model, isCompact: isCompact)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            // Keys from `EditorShortcut`, the list the iPad editor uses too (AC-23).
            Button(action: model.undo) { Label(MacCommand.undo.title, systemImage: "arrow.uturn.backward") }
                .keyboardShortcut(EditorShortcut.undo.key)
                .disabled(!model.canUndo)
                .help(MacCommand.undo.help)
                .accessibilityIdentifier("editor.undo")
            Button(action: model.redo) { Label(MacCommand.redo.title, systemImage: "arrow.uturn.forward") }
                .keyboardShortcut(EditorShortcut.redo.key)
                .disabled(!model.canRedo)
                .help(MacCommand.redo.help)
                .accessibilityIdentifier("editor.redo")
            // View › Show Original; \ is this toggle's (a bare key is never a menu row's).
            // Typed into a field (a text layer, a preset's name) \ is the field's character.
            Toggle(isOn: Binding(get: { model.showsBefore }, set: { shows in
                if !MacBareKey.forwardIfTyping(EditorShortcut.showOriginal.key) { model.showsBefore = shows }
            })) {
                Label(MacCommand.showOriginal.title, systemImage: "square.split.2x1")
            }
            .keyboardShortcut(EditorShortcut.showOriginal.key)
            .help(MacCommand.showOriginal.help)
            .accessibilityIdentifier("editor.before")
            Menu {
                Picker(String(localized: "Zoom", comment: "Mac viewer toolbar: the zoom popup"), selection: $zoom) {
                    Text(MacViewerZoom.fit.title).tag(MacViewerZoom.fit)
                }
                .pickerStyle(.inline)
                // 1:1 needs a full-resolution render of the visible part: not yet.
                Button(MacViewerZoom.actual.title) {}.disabled(true)
            } label: {
                // command: zoomToFit — the popup shows the zoom chosen (Fit; 1:1 is off for now).
                Text(zoom.title)
            }
            .fixedSize()
            .help(String(localized: "Zoom", comment: "Mac viewer toolbar: the zoom popup"))
            // ⇧⌘E is File › Save and Export…'s, ⌥⌘I View › Show Inspector's (`MacLibraryCommands`).
            Button { model.asksExport = true } label: {
                Label(MacCommand.saveAndExport.toolbarTitle, systemImage: "square.and.arrow.up")
            }
            .disabled(model.load != .ready)
            .help(MacCommand.saveAndExport.help)
            .accessibilityIdentifier("editor.export")
            Button { showsInspector.toggle() } label: {
                Label(MacCommand.toggleInspector.title(shown: showsInspector), systemImage: "sidebar.right")
            }
            .help(MacCommand.toggleInspector.help(shown: showsInspector))
            .accessibilityIdentifier("editor.inspector")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let note = model.exportNote {
                MacEditorExportNoteView(note: note, stop: model.cancelExport) { model.exportNote = nil }
            }
            if model.isPhotosLibrary {
                // Nothing is in Photos until Done (board `MAC_EditPhotos`): no "Saved".
                MacEditorDoneFailure(model: model)
            } else {
                MacEditorSaveStatus(state: model.saveState == .held && !model.savingNeedsUnlock ? .saving : model.saveState,
                                    retry: model.retrySave, unlock: { model.unlockToSave() }, isCompact: isCompact)
            }
            Button {
                asksRevert = true
            } label: {
                // command: revertToOriginal — under 1100pt the short word keeps Done out of » (AC-4);
                // the row's whole name is the tooltip and what VoiceOver reads.
                Text(isCompact ? MacCommand.revertToOriginal.narrowToolbarTitle : MacCommand.revertToOriginal.title)
            }
            .disabled(model.recipe == .identity || model.load != .ready)
            .help(MacCommand.revertToOriginal.title)
            .accessibilityLabel(MacCommand.revertToOriginal.title)
            .accessibilityIdentifier("editor.revert")
            if model.isPhotosLibrary {
                MacEditorDoneButton(model: model)
            }
        }
    }
}

/// The words of edits held for ShotDex Unlock (FS-27 §5): leaving the
/// editor and Quit ask the same question.
enum MacHeldEditsCopy {
    static let title = String(localized: "Discard Unsaved Edits?", comment: "Mac editor: leaving with file photo edits that were not saved because saving needs ShotDex Unlock")
    static let message = String(localized: "Your edits haven't been saved, and saving needs ShotDex Unlock. Discarding them can't be undone.", comment: "Editor, iOS and Mac: leaving with file photo edits held because saving needs ShotDex Unlock")
    static let discard = String(localized: "Discard Changes", comment: "Editor: confirm discarding unsaved edits")
    static let unlock = String(localized: "Unlock ShotDex…", comment: "Editor, iOS and Mac: in the leave-without-saving alert, opens the Unlock sheet to save the edits held for ShotDex Unlock")
}

/// The editor's fixed numbers (board `MAC_Edit`, FS-18.03 §1).
enum MacEditorMetrics {
    static let inspectorWidth: CGFloat = 320
    /// The tool switcher: five words, or five icons under 1100pt (FS-18.01 §4).
    static let toolsWidth: CGFloat = 316
    /// A glyph's cell in a narrow toolbar capsule (editor tools, Cull's Loupe · Grid)
    /// and the glyph in it.
    static let glyphCell = CGSize(width: 34, height: 32)
    static let glyphSize: CGFloat = 14
    /// Five cells, the capsule's 2pt between them and 2pt inset.
    static let compactToolsWidth: CGFloat = 5 * glyphCell.width + 4 * 2 + 2 * 2
}

/// Adjust · Crop · Mask · Heal · Markup (316); five icons (182) under 1100pt.
private struct MacEditorTools: View {
    @Bindable var model: MacEditorModel
    var isCompact = false

    var body: some View {
        HStack(spacing: 2) {
            // Image › Editor ▸ has the same five rows (AC-17).
            ForEach(MacCommand.editorTools.indices, id: \.self) { index in
                live(MacCommand.editorTools[index].tool, MacCommand.editorTools[index].command.title)
            }
        }
        .padding(2)
        .background(MacTheme.Editor.glass, in: Capsule())
        .overlay(Capsule().strokeBorder(MacTheme.Editor.glassStroke))
        .frame(width: isCompact ? MacEditorMetrics.compactToolsWidth : MacEditorMetrics.toolsWidth)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Tools", comment: "Mac editor: the tool switcher"))
    }

    private func live(_ tool: MacEditorModel.Tool, _ title: String) -> some View {
        let isOn = model.tool == tool
        return Button { model.tool = tool } label: {
            // command: editorAdjust editorCrop editorMask editorHeal editorMarkup — `title` is the tool's row (`MacCommand.editorTools`).
            Group {
                if isCompact {
                    Image(systemName: Self.symbol(tool))
                        .font(.system(size: MacEditorMetrics.glyphSize, weight: isOn ? .semibold : .regular))
                } else {
                    // command: editorAdjust editorCrop editorMask editorHeal editorMarkup
                    Text(title)
                        .font(.system(size: 13, weight: isOn ? .semibold : .regular))
                }
            }
            .foregroundStyle(isOn ? MacTheme.Editor.label : MacTheme.Editor.secondaryText)
            .frame(maxWidth: .infinity, minHeight: MacEditorMetrics.glyphCell.height)
            .background(isOn ? MacTheme.Editor.pressed : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // The tool's name on hover (the icon's only words under 1100pt); VoiceOver reads it either way.
        .help(title)
        .accessibilityLabel(title)
        .disabled(model.load != .ready)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityIdentifier("editor.tool.\(tool.rawValue)")
    }

    /// The iPad editor's glyphs (`EditorToolBar`), so one tool looks the same everywhere.
    static func symbol(_ tool: MacEditorModel.Tool) -> String {
        switch tool {
        case .adjust: "slider.horizontal.3"
        case .crop: "crop.rotate"
        case .mask: "circle.dashed"
        case .heal: "bandage"
        case .markup: "pencil.tip.crop.circle"
        }
    }

}

/// The last export, in the toolbar: Saving… with Stop, then "Saved
/// DSCF4127 (edited).jpg · Show in Finder" (gone after a while), or why not
/// (stays until closed). It belongs to the export, not to the photo open.
private struct MacEditorExportNoteView: View {
    let note: MacExportNote
    let stop: () -> Void
    let dismiss: () -> Void

    /// The whole line, for the tooltip of the clipped one.
    static func words(_ note: MacExportNote) -> String {
        switch note {
        case .running(let name): String(localized: "Saving \(name)…", comment: "Mac editor toolbar: an export is writing")
        case .written(let url): url.path
        case .skipped(let words), .failed(let words): words
        }
    }

    @State private var showsWords = false

    var body: some View {
        // Compact, so Saved status and Revert keep their places in the toolbar:
        // a word and an icon; the file name and the reason are one click away.
        HStack(spacing: 6) {
            switch note {
            case .running:
                ProgressView().controlSize(.mini)
                Text("Saving…", comment: "Mac editor toolbar: an export is writing").foregroundStyle(.secondary)
                Button(String(localized: "Stop", comment: "Mac editor toolbar: stop the export"), action: stop)
                    .buttonStyle(.link)
                    .accessibilityIdentifier("editor.exportStop")
            case .written(let url):
                Label(String(localized: "Saved", comment: "Mac editor toolbar: an export was written"), systemImage: "checkmark.circle")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(String(localized: "Saved \(url.lastPathComponent)", comment: "Mac editor toolbar: an export was written"))
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    dismiss()
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Show \(url.lastPathComponent) in Finder", comment: "Mac editor toolbar: reveal the exported file"))
                .accessibilityLabel(String(localized: "Show in Finder", comment: "Mac editor toolbar: reveal the exported file"))
                .accessibilityIdentifier("editor.exportReveal")
            case .skipped, .failed:
                Button { showsWords = true } label: {
                    if case .failed = note {
                        Label(String(localized: "Not Exported", comment: "Mac editor toolbar: the export failed; a click says why"),
                              systemImage: "exclamationmark.triangle")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(MacTheme.redText)
                    } else {
                        Label(String(localized: "Not Written", comment: "Mac editor toolbar: the export wrote nothing (Skip, Stop); a click says why"),
                              systemImage: "info.circle")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("editor.exportWhy")
                .popover(isPresented: $showsWords, arrowEdge: .bottom) {
                    Text(Self.words(note))
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 260, alignment: .leading)
                        .padding(12)
                }
            }
            if !note.isRunning {
                Button(action: dismiss) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Dismiss", comment: "Mac editor toolbar: hide the export note"))
                .accessibilityIdentifier("editor.exportDismiss")
            }
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.exportNote")
        // A saved file is said for a while; a skip or a failure waits to be read.
        .task(id: note) {
            guard case .written = note else { return }
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { dismiss() }
        }
    }
}

private struct MacEditorSaveStatus: View {
    let state: MacEditorModel.SaveState
    let retry: () -> Void
    /// "Not Saved" (held for ShotDex Unlock): the Unlock sheet.
    let unlock: () -> Void
    /// Under 1100pt "Edited · Saved" is its checkmark, the words in the tooltip.
    var isCompact = false

    var body: some View {
        switch state {
        case .unchanged:
            EmptyView()
        case .saving:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("Saving…", comment: "Mac editor toolbar: the edit is being written").foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
        case .saved:
            let words = String(localized: "Edited · Saved", comment: "Mac editor toolbar: the edit is in the sidecar")
            Group {
                if isCompact {
                    // A tooltip needs somewhere to hover: at least 20×16 (FS-18.01 §9).
                    Label(words, systemImage: "checkmark").labelStyle(.iconOnly)
                        .frame(minWidth: 20, minHeight: 16)
                        .contentShape(Rectangle())
                        .help(words)
                } else {
                    Label(words, systemImage: "checkmark").labelStyle(.titleAndIcon)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("editor.saved")
        case .failed:
            Button(action: retry) {
                Label(String(localized: "Couldn't Save — Try Again", comment: "Mac editor toolbar: the edit was not written; a click writes it again"),
                      systemImage: "exclamationmark.triangle")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 12))
                    .foregroundStyle(MacTheme.redText)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("editor.retrySave")
        case .held:
            // Not red: nothing failed. The lock says why (FS-27 §5).
            let words = UnlockCopy.editedNotSaved
            Button(action: unlock) {
                Label(words, systemImage: "lock.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(UnlockCopy.sentence(PaidAction.editorSave.reason, device: .mac))
            .accessibilityLabel(words)
            .accessibilityValue(UnlockCopy.requiresUnlock)
            .accessibilityIdentifier("editor.heldForUnlock")
        }
    }
}

// MARK: - Canvas

private struct MacEditorCanvas: View {
    let model: MacEditorModel
    let zoom: MacViewerZoom

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                switch model.load {
                case .loading:
                    ProgressView().controlSize(.small)
                case .unavailable(let reason):
                    VStack(spacing: 8) {
                        Image(systemName: "photo").font(.system(size: 28)).foregroundStyle(.secondary)
                        Text(reason).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 360)
                    }
                    .accessibilityElement(children: .combine)
                case .ready:
                    if model.renderFailed {
                        Text("ShotDex can't show this edit. Undo or change it to try again.", comment: "Mac editor: the render failed")
                            .font(.caption).padding(8)
                            .background(.black.opacity(0.7), in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 12)
                            .zIndex(1)
                    }
                    if let preview = model.preview {
                        let image = Image(decorative: preview, scale: 1)
                        Group {
                            if zoom == .actual {
                                ScrollView([.horizontal, .vertical]) {
                                    image.resizable().overlay { clipping }
                                        .accessibilityLabel(canvasLabel)
                                        // The original's size, whichever preview is up (a drag's is smaller).
                                        .frame(width: model.sourceSize.width / 2, height: model.sourceSize.height / 2)
                                }
                            } else {
                                let rect = Self.fitRect(preview, in: geometry.size)
                                ZStack(alignment: .topLeading) {
                                    image.resizable()
                                        .overlay { if model.tool != .crop { clipping } }
                                        .accessibilityLabel(canvasLabel)
                                        .frame(width: rect.width, height: rect.height)
                                        .offset(x: rect.minX, y: rect.minY)
                                    if model.tool == .crop, !model.showsBefore {
                                        MacEditorCropOverlay(model: model, imageRect: rect)
                                    } else if model.tool == .mask, !model.showsBefore {
                                        MacEditorMaskOverlay(model: model, imageRect: rect)
                                    } else if model.tool == .markup, !model.showsBefore {
                                        MacEditorMarkupOverlay(model: model, imageRect: rect)
                                    } else if model.tool == .heal, !model.showsBefore {
                                        MacEditorHealOverlay(model: model, imageRect: rect)
                                    } else if model.isPickingColor {
                                        MacEditorColorPicker(model: model, imageRect: rect)
                                    }
                                }
                                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                                .coordinateSpace(name: MacEditorCropOverlay.space)
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            if model.showsBefore {
                                Text("Original", comment: "Mac editor: Before and After shows the original")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.black.opacity(0.6), in: Capsule())
                                    .padding(40)
                            }
                        }

                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            // FS-27 §5, AC-22: once per editor session after the free week, 4 s.
            .overlay(alignment: .top) {
                if model.showsUnlockPill {
                    Label(UnlockCopy.editorPill, systemImage: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(.top, 8)
                        .transition(.opacity)
                        .accessibilityIdentifier("editor.unlockPill")
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.showsUnlockPill)
            // VoiceOver hears the pill too (FS-27 §5), as on iOS.
            .onChange(of: model.showsUnlockPill) { _, shown in
                guard shown else { return }
                NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested,
                                     userInfo: [.announcement: UnlockCopy.editorPill,
                                                .priority: NSAccessibilityPriorityLevel.high.rawValue])
            }
        }
    }

    private var canvasLabel: String {
        model.showsBefore
            ? String(localized: "\(model.details.fileName), original", comment: "Mac editor canvas, VoiceOver")
            : String(localized: "\(model.details.fileName), edited", comment: "Mac editor canvas, VoiceOver")
    }

    /// The photo fitted in the canvas, 36 top · 35 sides · 28 bottom (board).
    static func fitRect(_ image: CGImage, in size: CGSize) -> CGRect {
        let area = CGRect(x: 35, y: 36, width: max(1, size.width - 70), height: max(1, size.height - 64))
        let scale = min(area.width / CGFloat(max(1, image.width)), area.height / CGFloat(max(1, image.height)))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        return CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    @ViewBuilder
    private var clipping: some View {
        if let clipping = model.clipping, !model.showsBefore {
            Image(decorative: clipping, scale: 1).resizable().allowsHitTesting(false)
        }
    }
}

// MARK: - Filmstrip

/// 84×56 tiles, the photo open in a white ring, edited ones badged; "3 of 48".
private struct MacEditorFilmstrip: View {
    let model: MacEditorModel

    var body: some View {
        HStack(spacing: 12) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        ForEach(model.ids.indices, id: \.self) { index in
                            let id = model.ids[index]
                            Button {
                                // ⌘-click picks photos to sync to, Shift-click a run of them; a plain click opens.
                                let flags = NSEvent.modifierFlags
                                if flags.contains(.command) || flags.contains(.shift) {
                                    model.toggleSyncTarget(at: index, extending: flags.contains(.shift))
                                } else {
                                    model.open(at: index)
                                }
                            } label: {
                                let isTarget = model.syncTargets.contains(id)
                                MacEditorStripTile(photoId: id)
                                    .frame(width: 84, height: 56)
                                    // While syncing is set up, the photos left out step back.
                                    .overlay { if !model.syncTargets.isEmpty, !isTarget, index != model.index { Color.black.opacity(0.28) } }
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .overlay(RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(index == model.index ? Color.white : isTarget ? MacTheme.Editor.accent : Color.clear,
                                                      lineWidth: index == model.index && !model.syncTargets.isEmpty ? 3 : 2))
                                    .overlay(alignment: .bottomTrailing) {
                                        if model.failedIds.contains(id) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .font(.system(size: 9))
                                                .foregroundStyle(MacTheme.redText)
                                                .frame(width: 16, height: 16)
                                                .background(.black.opacity(0.6), in: Circle())
                                                .padding(4)
                                                .accessibilityLabel(String(localized: "Not saved", comment: "Mac editor filmstrip: a photo whose edit failed to save"))
                                        } else if model.editedIds.contains(id) {
                                            Image(systemName: "slider.horizontal.3")
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 16, height: 16)
                                                .background(.black.opacity(0.6), in: Circle())
                                                .padding(4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            // While a sync writes, the photos stay put: opening one now would read it half-done.
                            .disabled(model.isSyncing)
                            .accessibilityAction(named: model.syncTargets.contains(id)
                                                 ? String(localized: "Remove from Sync", comment: "Mac editor filmstrip, VoiceOver action")
                                                 : String(localized: "Add to Sync", comment: "Mac editor filmstrip, VoiceOver action")) {
                                model.toggleSyncTarget(at: index, extending: false)
                            }
                            .help(String(localized: "Click to edit · ⌘-click to pick for a sync · ⇧-click for a run", comment: "Mac editor filmstrip tile tooltip"))
                            .id(id)
                            .accessibilityLabel(String(localized: "Photo \(index + 1)", comment: "Mac editor filmstrip tile, VoiceOver"))
                            .accessibilityValue(model.editedIds.contains(id) ? String(localized: "Edited", comment: "Mac editor filmstrip tile, VoiceOver") : "")
                            .accessibilityAddTraits(index == model.index ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .onAppear { proxy.scrollTo(model.currentId, anchor: .center) }
                .onChange(of: model.index) { withAnimation { proxy.scrollTo(model.currentId, anchor: .center) } }
            }
            if let progress = model.syncProgress {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Syncing \(progress.done.formatted()) of \(progress.total.formatted())…", comment: "Mac editor filmstrip: a sync running")
                        .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(.trailing, 16)
                .accessibilityIdentifier("editor.sync.progress")
            } else if model.syncTargets.isEmpty {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(localized: "\((model.index + 1).formatted()) of \(model.ids.count.formatted())", comment: "Mac editor filmstrip: position"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let note = model.syncNote {
                        Text(note).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                            .frame(maxWidth: 220, alignment: .trailing)
                            .accessibilityIdentifier("editor.sync.note")
                    }
                }
                .padding(.trailing, 16)
            } else {
                VStack(alignment: .trailing, spacing: 4) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\((model.syncTargets.count + 1).formatted()) selected", comment: "Mac editor filmstrip: photos picked for a sync, the open one included")
                            .font(.system(size: 12, weight: .semibold))
                        Text("of \(model.ids.count.formatted())", comment: "Mac editor filmstrip: of how many").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                    HStack(spacing: 6) {
                        Button(String(localized: "Clear", comment: "Mac editor filmstrip: drop the sync picks")) { model.syncTargets = [] }
                            .controlSize(.small)
                            .accessibilityIdentifier("editor.sync.clear")
                        Button(String(localized: "Sync \(model.syncTargets.count)…", comment: "Mac editor filmstrip: open the sync sheet")) {
                            // Sync writes into other photos: a batch edit (FS-27 §3.2).
                            model.runPaid(.batchEdit) { model.asksSync = true }
                        }
                            .disabled(model.isSyncing)
                            .controlSize(.small)
                            .macKey(.syncEdits)
                            .help(String(localized: "Sync this photo's edit to the selected photos (⇧⌘S)", comment: "Mac editor filmstrip"))
                            .accessibilityIdentifier("editor.sync.open")
                    }
                }
                .padding(.trailing, 16)
            }
        }
        .frame(height: 84)
        .background(MacTheme.Editor.panelSolid)
        .overlay(alignment: .top) { Rectangle().fill(MacTheme.Editor.hairline).frame(height: 1) }
    }
}

/// A strip tile: the demo's picture, a file photo's thumbnail, or Photos'.
private struct MacEditorStripTile: View {
    let photoId: String
    @Environment(MacDependencies.self) private var dependencies
    @State private var image: CGImage?
    @State private var tried = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else if tried {
                MacAssetCover(assetId: photoId, side: 168)
            } else {
                MacTheme.fill2
            }
        }
        .task(id: photoId) {
            if let picture = MacRootWindow.demoPicture?(photoId) { image = picture; tried = true; return }
            let thumbnails = dependencies.photoLibrary.fileThumbnails, id = photoId
            let found = await Task.detached(priority: .utility) {
                thumbnails.image(for: id)?.cgImage(forProposedRect: nil, context: nil, hints: nil).map(StripImage.init)
            }.value
            image = found?.image
            tried = true
        }
    }
}

private struct StripImage: @unchecked Sendable {
    let image: CGImage
}

// MARK: - Words

enum MacEditorWords {
    /// "2026 Japan · Fujifilm X-T5 · XF56mmF1.2 R WR · 3 of 48".
    @MainActor
    static func subtitle(_ model: MacEditorModel) -> String {
        if !model.syncTargets.isEmpty {
            return ([String(localized: "\((model.syncTargets.count + 1).formatted()) of \(model.ids.count.formatted()) selected",
                            comment: "Mac editor subtitle while photos are picked for a sync"),
                     model.details.camera, model.details.lens].compactMap { $0 }).joined(separator: " · ")
        }
        if let name = model.previewName {
            return String(localized: "Previewing “\(name)” · \((model.index + 1).formatted()) of \(model.ids.count.formatted())",
                          comment: "Mac editor: the subtitle while a look is under the pointer")
        }
        return [model.details.sourceName, model.details.camera, lensWords(model.details),
         String(localized: "\((model.index + 1).formatted()) of \(model.ids.count.formatted())", comment: "Mac editor: position in the strip")]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The lens, or — a phone's built-in camera, whose lens name is the phone
    /// over again ("iPhone 16 Pro back triple camera 6.765mm f/1.78") — the
    /// focal length: "24 mm" (board `MAC_EditPhotos`).
    static func lensWords(_ details: MacEditorModel.Details) -> String? {
        let focal = details.equivalentFocalLength ?? details.focalLength
        guard let lens = details.lens, !lens.isEmpty else {
            return focal.map { "\(Int($0.rounded())) mm" }
        }
        let isBuiltIn = lens.localizedCaseInsensitiveContains("camera")
            || details.camera.map { !$0.isEmpty && lens.localizedCaseInsensitiveContains($0) } == true
        guard isBuiltIn, let focal else { return lens }
        return "\(Int(focal.rounded())) mm"
    }
}
