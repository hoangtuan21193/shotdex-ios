import SwiftUI

/// A short line at the foot of the window after a run that leaves no screen
/// of its own — what a Move did (FS-19.04 §2's banner). Only the front window
/// shows it; it goes after a few seconds or on a click.
struct MacToast: ViewModifier {
    @Environment(\.appearsActive) private var appearsActive
    @State private var text: String?
    @State private var hideTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let text {
                    Text(text)
                        .font(.system(size: 13))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(MacTheme.separator))
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 2)
                        .padding(.bottom, 24)
                        .onTapGesture {
                            // Seen: a reminder waiting to know so must not come back.
                            MacToast.clickedLine = text
                            self.text = nil
                        }
                        .transition(.opacity)
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            .animation(.easeOut(duration: 0.2), value: text)
            // What is up, for whoever must not talk over it (the trial
            // reminder, row 29k) or must know its line stayed up. Only this
            // window's own line is cleared: another window may show one now.
            .onChange(of: text) { old, line in
                if let line {
                    MacToast.showingLine = line
                } else if MacToast.showingLine == old {
                    MacToast.showingLine = nil
                }
            }
            // A window closed with its toast up never sees `text` change.
            .onDisappear {
                if let text, MacToast.showingLine == text { MacToast.showingLine = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: .macToast)) { note in
                guard appearsActive, let line = note.object as? String, !line.isEmpty else { return }
                text = line
                // At once, not a frame later in onChange: a reminder asks
                // right after posting.
                MacToast.showingLine = line
                MacToast.postedLine = line
                AccessibilityNotification.Announcement(line).post()
                hideTask?.cancel()
                hideTask = Task {
                    try? await Task.sleep(for: Self.duration)
                    guard !Task.isCancelled else { return }
                    text = nil
                }
            }
    }
}

extension MacToast {
    /// The line on screen now, in whichever window shows it (only the front
    /// one does); nil when none is up.
    @MainActor static var showingLine: String?
    /// The last line a window put up, kept after it goes: a reminder
    /// whose wait was cancelled asks whether it reached the screen.
    @MainActor static var postedLine: String?
    /// The last line a click dismissed: it was seen.
    @MainActor static var clickedLine: String?

    /// Long enough for a line of two sentences.
    static var duration: Duration {
        #if DEBUG
        // A UI script photographs the toast (row 13b), which 5 s does not survive.
        if ProcessInfo.processInfo.arguments.contains("-ShotDexStickyBanner") { return .seconds(3600) }
        #endif
        return .seconds(5)
    }
}

extension Notification.Name {
    /// A line for `MacToast`, the text as the object.
    static let macToast = Notification.Name("macToast")
}
