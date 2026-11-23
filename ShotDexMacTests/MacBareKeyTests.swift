import AppKit
@testable import ShotDex
import Testing

/// The Mac editor's bare `\` (Show Original) while a field is typed in:
/// the character goes to the field, the toggle stays (row 24i4). A click
/// with a field focused is still a click.
@MainActor
struct MacBareKeyTests {
    @Test func aKeyInATextViewIsTyping() throws {
        #expect(MacBareKey.isTyping(try Self.key("\\"), firstResponder: NSTextView()))
        #expect(!MacBareKey.isTyping(try Self.key("\\", type: .keyUp), firstResponder: NSTextView()))
    }

    /// The character lands where the caret is, and the toggle is told not to flip.
    @Test func aTypedBackslashGoesIntoTheField() throws {
        let field = NSTextView()
        field.string = "ab"
        field.setSelectedRange(NSRange(location: 1, length: 0))
        #expect(MacBareKey.forward(EditorShortcut.showOriginal.key, into: field, event: try Self.key("\\")))
        #expect(field.string == "a\\b")
    }

    /// A selection is replaced, as typing replaces it.
    @Test func aSelectionIsReplaced() throws {
        let field = NSTextView()
        field.string = "abc"
        field.setSelectedRange(NSRange(location: 1, length: 1))
        #expect(MacBareKey.forward(EditorShortcut.showOriginal.key, into: field, event: try Self.key("\\")))
        #expect(field.string == "a\\c")
    }

    /// Mid-composition (marked text), a key-up, or a read-only text view: nothing typed.
    @Test func compositionKeyUpAndReadOnlyAreLeftAlone() throws {
        let composing = NSTextView()
        composing.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0),
                                replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(!MacBareKey.forward(EditorShortcut.showOriginal.key, into: composing, event: try Self.key("\\")))
        #expect(composing.string == "ni")
        let field = NSTextView()
        #expect(!MacBareKey.forward(EditorShortcut.showOriginal.key, into: field, event: try Self.key("\\", type: .keyUp)))
        let readOnly = NSTextView()
        readOnly.isEditable = false
        #expect(!MacBareKey.forward(EditorShortcut.showOriginal.key, into: readOnly, event: try Self.key("\\")))
        #expect(field.string.isEmpty && readOnly.string.isEmpty)
    }

    @Test func nothingIsTypedOutsideAField() throws {
        let field = NSTextView()
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        #expect(!MacBareKey.forward(EditorShortcut.showOriginal.key, into: field, event: click))
        #expect(!MacBareKey.forward(EditorShortcut.showOriginal.key, into: nil, event: try Self.key("\\")))
        #expect(!MacBareKey.forward(EditorShortcut.showOriginal.key, into: NSView(), event: try Self.key("\\")))
        // A key with modifiers, or no character, is never typed.
        #expect(!MacBareKey.forward(EditorShortcut.undo.key, into: field, event: try Self.key("z")))
        #expect(!MacBareKey.forward(EditorShortcut.cancel.key, into: field, event: try Self.key("\u{1b}")))
        #expect(field.string.isEmpty)
    }

    @Test func aKeyWithNoFieldIsTheShortcut() throws {
        #expect(!MacBareKey.isTyping(try Self.key("\\"), firstResponder: NSView()))
        #expect(!MacBareKey.isTyping(try Self.key("\\"), firstResponder: nil))
    }

    @Test func aClickIsNeverTyping() throws {
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        #expect(!MacBareKey.isTyping(click, firstResponder: NSTextView()))
        #expect(!MacBareKey.isTyping(nil, firstResponder: NSTextView()))
    }


    private static func key(_ characters: String, type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                      context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                      isARepeat: false, keyCode: 42))
    }
}
