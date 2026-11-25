import Foundation

/// The photo editor's keys — **one** list for the Mac editor and the iPad
/// editor with a hardware keyboard (FS-18.01b §3, FS-21; AC-23), so the two
/// never drift apart the way they had: the iPad had ⌘C/⌘V for the edit, B for
/// Before, ⌘0 for Fit or Fill and ⌘\ for the tools, the Mac none of those.
///
/// Rules the list keeps:
/// - ⌘C, ⌘V and ⌘0 stay the system's (text, and Photos' "actual size"):
///   the edit is copied with **⇧⌘C** and pasted with **⇧⌘V**, as Photos for the Mac.
/// - **\\** shows the original, as Lightroom; **Z** toggles the canvas's two
///   zooms (01b §3: Z is the zoom key, Space never is) — fit ⇄ fill on the iPad;
///   on the Mac it waits for the editor's 1:1 render (Actual Size is off there).
/// - **⌃⌘S** is the sidebar (the editor's presets and history), the system's key.
/// - **⌘↩** is Done (writes the edit, Photos library pictures); Esc backs out of
///   the tool in use, then leaves.
///
/// A key with no modifier answers only while nobody is typing.
enum EditorShortcut: String, CaseIterable, Identifiable, Sendable {
    case undo, redo, copyEdits, pasteEdits, showOriginal, compare, toggleSidebar, zoomFitActual, done, cancel

    var id: String { rawValue }

    typealias Key = VideoShortcut.Key

    var key: Key {
        switch self {
        case .undo: Key(input: .character("z"), modifiers: [.command])
        case .redo: Key(input: .character("z"), modifiers: [.command, .shift])
        case .copyEdits: Key(input: .character("c"), modifiers: [.command, .shift])
        case .pasteEdits: Key(input: .character("v"), modifiers: [.command, .shift])
        case .showOriginal: Key(input: .character("\\"))
        case .compare: Key(input: .character("b"))
        case .toggleSidebar: Key(input: .character("s"), modifiers: [.control, .command])
        case .zoomFitActual: Key(input: .character("z"))
        case .done: Key(input: .returnKey, modifiers: [.command])
        case .cancel: Key(input: .escape)
        }
    }

    /// The row's words in a list of keys (Help › Keyboard Shortcuts, the iPad's ⌘ overlay).
    var title: String {
        switch self {
        case .undo: String(localized: "Undo", comment: "Editor keyboard shortcut (⌘Z)")
        case .redo: String(localized: "Redo", comment: "Editor keyboard shortcut (⇧⌘Z)")
        case .copyEdits: String(localized: "Copy Edits", comment: "Editor keyboard shortcut (⇧⌘C): copy this photo's look")
        case .pasteEdits: String(localized: "Paste Edits", comment: "Editor keyboard shortcut (⇧⌘V): lay the copied look on this photo")
        case .showOriginal: String(localized: "Show Original", comment: "Editor keyboard shortcut (\\): the photo before the edit")
        case .compare: String(localized: "Compare Before and After", comment: "Editor keyboard shortcut (B): split the photo, original left and edit right")
        case .toggleSidebar: String(localized: "Show or Hide Sidebar", comment: "Editor keyboard shortcut (⌃⌘S): the presets and history panel")
        case .zoomFitActual: String(localized: "Toggle Zoom", comment: "Editor keyboard shortcut (Z): the canvas's two zooms (fit ⇄ fill on iPad)")
        case .done: String(localized: "Done", comment: "Editor keyboard shortcut (⌘↩): write the edit")
        case .cancel: String(localized: "Cancel", comment: "Editor keyboard shortcut (Esc): back out of the tool, then leave")
        }
    }

    /// The keycaps a list draws: "⇧⌘C", "\\", "Z", "Esc".
    var keyLabel: String { VideoShortcut.label(key) }
}
