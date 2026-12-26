import SwiftUI
import ShotDexKit

/// Types a caption straight over the photo, the way Snapseed's Text tool does,
/// rather than in a sheet that slides up and hides the picture.
///
/// A full-stage layer: the photo dims behind, a large centred field takes the
/// middle with the keyboard under it, and Cancel / Done sit up top level with the
/// Dynamic Island — the same shape as the drawing sub-mode's bar. The token chips
/// ride above the keyboard, which is the one reason ShotDex's text entry earns more
/// than a bare field: they are how a caption becomes reusable across photos.
struct EditorInlineTextEditor: View {
    @Environment(\.theme) private var theme
    /// Video Studio: Done and the caret are white — its accent is Export's.
    @Environment(\.editorUsesNeutralSelection) private var usesNeutralSelection
    let initialText: String
    let tokens: OverlayTokenValues
    /// Whether the token chips ride above the keyboard. Off in the Video Studio,
    /// where a caption has no EXIF to draw on.
    let showsTokens: Bool
    let alignment: OverlayTextAlignment
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(
        initialText: String,
        tokens: OverlayTokenValues,
        showsTokens: Bool = true,
        alignment: OverlayTextAlignment,
        onCommit: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initialText = initialText
        self.tokens = tokens
        self.showsTokens = showsTokens
        self.alignment = alignment
        self.onCommit = onCommit
        self.onCancel = onCancel
        _text = State(initialValue: initialText)
    }

    var body: some View {
        ZStack {
            // Dims the photo so the words are the only bright thing, and swallows
            // touches so nothing behind reacts while typing.
            theme.scrim
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { isFocused = true }

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                field
                if showsTokens, OverlayTokenResolver.containsKnownToken(text) {
                    preview
                }
                Spacer(minLength: 0)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if showsTokens {
                tokenBar
            }
        }
        .onAppear { isFocused = true }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button("Cancel") { onCancel() }
                .font(EditorTheme.font(.button))
                .foregroundStyle(theme.tools.secondaryText)
                .frame(minWidth: 56, minHeight: AppTheme.Size.minTouch, alignment: .leading)

            Spacer(minLength: 0)

            Button("Done") { onCommit(text) }
                .font(EditorTheme.font(.button, weight: .semibold))
                .foregroundStyle(usesNeutralSelection ? Color.white : theme.accent)
                .frame(minWidth: 52, minHeight: AppTheme.Size.minTouch, alignment: .trailing)
        }
        .padding(.horizontal, 26)
        .padding(.top, EditorLayoutMetrics.dynamicIslandRowTopInset)
    }

    /// A borderless multi-line field, centred and large, so it reads as writing on
    /// the photo rather than filling in a form. `TextEditor` over `TextField`: a
    /// caption is routinely two or three lines.
    private var field: some View {
        TextEditor(text: $text)
            .font(EditorTheme.glyph(size: 30, weight: .semibold))
            .multilineTextAlignment(textAlignment)
            .foregroundStyle(.white)
            .tint(usesNeutralSelection ? Color.white : theme.accent)
            .scrollContentBackground(.hidden)
            .background(.clear)
            .focused($isFocused)
            .frame(maxHeight: 220)
            .padding(.horizontal, 24)
            .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
            // `TextEditor` has no placeholder of its own; without one an empty
            // caption is a black screen with a caret the eye has to hunt for.
            .overlay(alignment: .top) {
                if text.isEmpty {
                    Text("Type a caption")
                        .font(EditorTheme.glyph(size: 30, weight: .semibold))
                        .foregroundStyle(theme.tools.dimText)
                        .multilineTextAlignment(textAlignment)
                        .frame(maxWidth: .infinity, alignment: placeholderAlignment)
                        .padding(.horizontal, 29)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                }
            }
    }

    private var placeholderAlignment: Alignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    /// What the tokens expand to on *this* photo, shown live so a caption full of
    /// braces is not written blind.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ON THIS PHOTO")
                .toolCaps()
            Text(resolved.isEmpty ? "Nothing — this photo has none of these values." : resolved)
                .font(EditorTheme.font(.subhead))
                .foregroundStyle(resolved.isEmpty ? DataColors.clipping : .white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.md)
        .background(theme.tools.control.opacity(0.9), in: RoundedRectangle.app(AppTheme.Radius.md))
        .padding(.horizontal, 24)
        .padding(.top, AppTheme.Spacing.lg)
    }

    private var resolved: String {
        OverlayTokenResolver.resolve(text, values: tokens)
    }

    /// Token chips above the keyboard: tapping one drops its placeholder into the
    /// caption at the caret.
    private var tokenBar: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(OverlayToken.allCases) { token in
                        Button {
                            insert(token)
                        } label: {
                            VStack(spacing: 1) {
                                Text(token.displayName)
                                    .font(EditorTheme.font(.footnote, weight: .medium))
                                Text(tokens.value(for: token) ?? "—")
                                    .font(EditorTheme.font(.tiny))
                                    .foregroundStyle(
                                        tokens.value(for: token) == nil
                                            ? theme.tools.dimText
                                            : theme.tools.secondaryText
                                    )
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, AppTheme.Spacing.md)
                            .padding(.vertical, 7)
                            .background(theme.tools.control, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(theme.tools.panel)
    }

    private var textAlignment: TextAlignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func insert(_ token: OverlayToken) {
        guard !TokenInsertion.atCaret(token.placeholder) else { return }
        text += TokenInsertion.padded(token.placeholder, after: text.last)
    }
}

/// Puts an EXIF token where the caret is, in whichever text field is focused.
@MainActor
enum TokenInsertion {
    /// False when no text field has the focus.
    static func atCaret(_ placeholder: String) -> Bool {
        UIApplication.shared.sendAction(#selector(UIResponder.insertOverlayToken(_:)), to: nil, from: placeholder as NSString, for: nil)
    }

    /// A token never runs into the word before it.
    nonisolated static func padded(_ placeholder: String, after previous: Character?) -> String {
        guard let previous, !previous.isWhitespace else { return placeholder }
        return " " + placeholder
    }
}

extension UIResponder {
    /// Through the field's own input, so its binding, caret and Undo follow.
    @objc fileprivate func insertOverlayToken(_ placeholder: Any?) {
        guard let placeholder = placeholder as? String, let input = self as? any UITextInput else { return }
        var previous: Character?
        if let caret = input.selectedTextRange?.start, let before = input.position(from: caret, offset: -1),
           let range = input.textRange(from: before, to: caret) {
            previous = input.text(in: range)?.last
        }
        input.insertText(TokenInsertion.padded(placeholder, after: previous))
    }
}
