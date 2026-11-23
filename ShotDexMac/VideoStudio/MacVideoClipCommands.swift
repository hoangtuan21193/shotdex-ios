import AppKit
import SwiftUI

extension FocusedValues {
    /// The Video Studio's project while its window is key: the menu bar's
    /// Clip menu acts on it (FS-18.01b §1).
    @Entry var macVideoStudio: VideoStudioModel?
}

/// The Clip menu (FS-18.01b §1, FS-12.17b §3): every Video Studio key, built
/// from the one shared list (`VideoShortcut`) so the menu, its keys and the
/// keys on iPad never disagree. Shown in place of Image while the studio is
/// the key window.
struct MacVideoClipMenu: View {
    let model: VideoStudioModel

    var body: some View {
        ForEach(Array(VideoShortcut.Group.allCases.enumerated()), id: \.offset) { index, group in
            if index > 0 { Divider() }
            ForEach(VideoShortcut.allCases.filter { $0.group == group && Self.isInMenu($0) }) { shortcut in
                item(shortcut)
            }
        }
        Divider()
        Toggle(String(localized: "Snapping", comment: "Mac menu: Clip › Snapping"), isOn: Binding(
            get: { model.snapsToEdits }, set: { model.snapsToEdits = $0 }))
            // keymap: N is Snapping, the studio's own bare key (Final Cut's); behind the same typing gate as `VideoShortcut`'s.
            .keyboardShortcut("n", modifiers: [])
            // Behind the same gate as the listed bare keys (typing, a frame trim's sheet, an error).
            .disabled(!VideoKeyboardRouter.passesGate(.addMarker, model: model))
    }

    /// Undo and Redo live in Edit (the toolbar's buttons own ⌘Z); Faster is
    /// L again, not a key of its own.
    static func isInMenu(_ shortcut: VideoShortcut) -> Bool {
        shortcut != .undo && shortcut != .redo && shortcut != .faster
    }

    @ViewBuilder
    private func item(_ shortcut: VideoShortcut) -> some View {
        // Delete on a locked lane does nothing: off, not a silent click.
        let enabled = VideoKeyboardRouter.isEnabled(shortcut, model: model) && Self.isBuilt(shortcut)
            && !(shortcut == .delete && Self.selectionIsLocked(model))
        let button = Button(VideoStudioCopy.shortcutName(shortcut)) {
            if VideoKeyboardRouter.perform(shortcut, model: model) == .openExport {
                NotificationCenter.default.post(name: .macVideoOpenExport, object: MacVideoExportSheet.Mode.export.rawValue)
            }
        }
        .disabled(!enabled)
        // A bare key is text while a field has the keys: it is not a menu
        // key then (FS-12.17b §3, "silent while typing"). ⌘A too: in a
        // field it selects the text (Edit's), never every clip.
        if let key = shortcut.key, !(model.isTypingText && (key.isBare || Self.isTextEditing(shortcut))) {
            // keymap: `key` is a `VideoShortcut` key (the Clip menu's rows), converted for the menu.
            button.keyboardShortcut(Self.equivalent(key.input), modifiers: Self.modifiers(key.modifiers))
        } else {
            button
        }
    }

    /// Keys a text field uses for its own text.
    static func isTextEditing(_ shortcut: VideoShortcut) -> Bool { shortcut == .selectAll }

    static func selectionIsLocked(_ model: VideoStudioModel) -> Bool {
        if model.selectedClipID != nil || !model.selectedClipIDs.isEmpty { return model.isLaneLocked(.video) }
        if let id = model.selectedOverlayID { return model.isLaneLocked(.overlay(model.overlayLaneAssignment[id] ?? 0)) }
        if let id = model.selectedMusicID { return model.isLaneLocked(.music(model.musicLaneAssignment[id] ?? 0)) }
        return false
    }

    /// Export and Before and After come with their rows (52, 53).
    static func isBuilt(_ shortcut: VideoShortcut) -> Bool {
        shortcut != .beforeAfter
    }

    static func equivalent(_ input: VideoShortcut.Key.Input) -> KeyEquivalent {
        switch input {
        case .character(let character): KeyEquivalent(character)
        case .space: .space
        case .escape: .escape
        case .delete: .delete
        case .returnKey: .return
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        case .home: .home
        case .end: .end
        }
    }

    static func modifiers(_ set: Set<VideoShortcut.Key.Modifier>) -> EventModifiers {
        var modifiers: EventModifiers = []
        if set.contains(.command) { modifiers.insert(.command) }
        if set.contains(.shift) { modifiers.insert(.shift) }
        if set.contains(.option) { modifiers.insert(.option) }
        if set.contains(.control) { modifiers.insert(.control) }
        return modifiers
    }
}

/// Keeps `model.isTypingText` true while a text field of the studio window
/// has the keys, so the bare keys (Space, J, K, L, M…) stay text there.
struct MacVideoTypingWatcher: NSViewRepresentable {
    let model: VideoStudioModel

    func makeNSView(context: Context) -> Probe { Probe(model: model) }
    func updateNSView(_ view: Probe, context: Context) { view.attach(model) }

    final class Probe: NSView {
        private(set) var model: VideoStudioModel
        private var observation: NSKeyValueObservation?

        init(model: VideoStudioModel) {
            self.model = model
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// The desk handed a different project: the old one stops typing,
        /// the new one learns where the keys are now.
        func attach(_ newModel: VideoStudioModel) {
            guard newModel !== model else { return }
            model.isTypingText = false
            model = newModel
            model.isTypingText = window?.firstResponder is NSText
        }

        /// Invisible: clicks go through to the controls drawn over it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = window?.observe(\.firstResponder, options: [.initial, .new]) { [weak self] window, _ in
                let typing = window.firstResponder is NSText
                MainActor.assumeIsolated {
                    guard let self, self.model.isTypingText != typing else { return }
                    self.model.isTypingText = typing
                }
            }
        }
    }
}
