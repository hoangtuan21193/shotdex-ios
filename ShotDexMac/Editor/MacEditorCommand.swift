import Foundation

/// The editor's own words and keys. Nothing opens the editor any more (intent
/// library-focus): these left the menu bar's map with it, and stay only so
/// its sources compile until they are deleted.
enum MacEditorCommand: CaseIterable {
    case adjust, crop, mask, heal, markup, showOriginal, done

    var title: String {
        switch self {
        case .adjust: String(localized: "Adjust", comment: "Mac editor tool")
        case .crop: String(localized: "Crop", comment: "Mac editor tool")
        case .mask: String(localized: "Mask", comment: "Mac editor tool")
        case .heal: String(localized: "Heal", comment: "Mac editor tool")
        case .markup: String(localized: "Markup", comment: "Mac editor tool")
        case .showOriginal: EditorShortcut.showOriginal.title
        case .done: EditorShortcut.done.title
        }
    }

    /// Revert to Original… in a window under 1100pt.
    static let narrowRevertTitle = String(localized: "Revert…", comment: "Mac editor toolbar: Revert to Original… in a narrow window")

    static let tools: [(command: MacEditorCommand, tool: MacEditorModel.Tool)] = [
        (.adjust, .adjust), (.crop, .crop), (.mask, .mask), (.heal, .heal), (.markup, .markup),
    ]
}
