import SwiftUI

/// The Domain's key (`VideoShortcut.Key`, also `EditorShortcut.Key` and the
/// Mac's `MacCommand` keys) as SwiftUI's — one conversion for the iPad's and
/// the Mac's keyboard, so a list of keys and the keys that run never differ.
extension VideoShortcut.Key {
    var keyEquivalent: KeyEquivalent {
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

    /// For `.keyboardShortcut(_:)`'s optional form: `isTyping ? nil : key.keyboardShortcut`.
    var keyboardShortcut: KeyboardShortcut {
        KeyboardShortcut(keyEquivalent, modifiers: eventModifiers)
    }

    var eventModifiers: EventModifiers {
        var modifiers: EventModifiers = []
        if self.modifiers.contains(.command) { modifiers.insert(.command) }
        if self.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if self.modifiers.contains(.option) { modifiers.insert(.option) }
        if self.modifiers.contains(.control) { modifiers.insert(.control) }
        return modifiers
    }
}

extension View {
    /// `.keyboardShortcut` from a key of one of the shared lists.
    func keyboardShortcut(_ key: VideoShortcut.Key) -> some View {
        keyboardShortcut(key.keyEquivalent, modifiers: key.eventModifiers)
    }
}
