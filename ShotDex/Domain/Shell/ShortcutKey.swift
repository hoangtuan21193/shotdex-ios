import Foundation

/// A key and its modifiers — the Domain's own type, not SwiftUI's. Every list
/// of shortcuts (`AppCommand`, `EditorShortcut`, the Mac's `MacCommand`) is
/// written in it, so the key that runs a command and the key a menu or a help
/// tag shows come from one value.
struct ShortcutKey: Equatable, Hashable, Sendable {
    enum Input: Equatable, Hashable, Sendable {
        case character(Character)
        case space, escape, delete, returnKey, leftArrow, rightArrow, home, end
    }

    enum Modifier: Equatable, Hashable, Sendable, Comparable {
        case control, option, shift, command

        var symbol: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            case .command: "⌘"
            }
        }
    }

    var input: Input
    var modifiers: Set<Modifier> = []

    /// A key with no modifier answers only while nobody is typing.
    var isBare: Bool { modifiers.isEmpty }

    /// The keycaps a list draws: "⌘B", "⇧←", "Space".
    var label: String {
        let modifiers = modifiers.sorted().map(\.symbol).joined()
        let input: String = switch input {
        case .character("="): "+"
        case .character("-"): "−"
        case .character(let character): String(character).uppercased()
        case .space: "Space"
        case .escape: "Esc"
        case .delete: "⌫"
        case .returnKey: "↩"
        case .leftArrow: "←"
        case .rightArrow: "→"
        case .home: "Home"
        case .end: "End"
        }
        return modifiers + input
    }
}
