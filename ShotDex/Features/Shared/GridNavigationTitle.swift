import SwiftUI

/// A grid screen's name with the date of what is on screen under it, for the
/// navigation bar's principal slot. The grid draws no date headers, so this
/// is where "when am I" lives.
///
/// Leading-aligned and stretched across the slot: centred, the block's width
/// followed the date's ("May 3" vs "September 23"), so both lines slid left
/// and right on every scroll.
struct GridNavigationTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
            if let subtitle {
                // A date, so a readout: the grid's own date labels' face
                // (DESIGN.md §2a).
                Text(subtitle)
                    .themeCaps(.caption, tight: true)
                    // Read as written, not as capitals.
                    .accessibilityLabel(Text(verbatim: subtitle))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.18), value: subtitle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension EnvironmentValues {
    /// The window is the Duo's inner display (`VideoStudioWindowClass.duoInner`),
    /// set once at the root by `resolvesDuoInner()`.
    @Entry var isDuoInner = false
}

extension View {
    /// Works out once, for every screen below, whether the window is the
    /// Duo's inner display.
    func resolvesDuoInner() -> some View {
        modifier(DuoInnerResolver())
    }
}

private struct DuoInnerResolver: ViewModifier {
    @State private var isDuoInner = false

    func body(content: Content) -> some View {
        content
            .environment(\.isDuoInner, isDuoInner)
            .onGeometryChange(for: Bool.self) { proxy in
                let insets = proxy.safeAreaInsets
                let window = VideoStudioWindowClass.windowSize(
                    content: proxy.size,
                    top: insets.top,
                    bottom: insets.bottom,
                    leading: insets.leading,
                    trailing: insets.trailing
                )
                return VideoStudioWindowClass.resolve(window: window, trailingInset: insets.trailing) == .duoInner
            } action: { isDuoInner = $0 }
    }
}

/// A grid screen's Select button. Spelled out, like Photos — except on the
/// Duo's inner display, whose vertical toolbar takes icon items only: a word
/// stays behind in the horizontal row on its own (DUO_LOOP row 1a).
struct SelectPhotosButton: View {
    @Environment(\.isDuoInner) private var isDuoInner
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isDuoInner {
                Label("Select", systemImage: "checkmark.circle")
            } else {
                Text("Select")
            }
        }
        .tint(.primary)
        .accessibilityLabel("Select photos")
    }
}


// MARK: - The vertical bar

extension ToolbarContent {
    /// Asks iOS to put this item in the vertical bar where there is one — the
    /// Duo cover's trailing 84pt (`UIBarButtonItem.AxisBehavior`, iOS 27.1).
    /// The system draws the strip and decides what fits; on every other
    /// device and earlier iOS the item stays in the horizontal bar.
    @ToolbarContentBuilder
    func prefersVerticalBar() -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            axisBehavior(.verticalPreferred)
        } else {
            self
        }
    }

    /// The same when `prefers`; otherwise held in the horizontal bar. A tool
    /// whose own rail holds the Duo inner display's strip keeps Cancel there,
    /// leading, where the Create tools have it: left to itself iOS moves a
    /// Cancel into the strip and over the rail's first cell (measured).
    @ToolbarContentBuilder
    func prefersVerticalBar(_ prefers: Bool) -> some ToolbarContent {
        if prefers {
            prefersVerticalBar()
        } else if #available(iOS 27.1, *) {
            axisBehavior(.horizontalOnly)
        } else {
            self
        }
    }
}

// MARK: - Cancel and confirm in a toolbar

/// A sheet's or cover's Cancel. From iOS 26 it is the system's ✕
/// (`ButtonRole.cancel`), the form Apple gives these buttons and the one
/// that fits the Duo cover's vertical bar; the title becomes its VoiceOver
/// label. Earlier iOS keeps the word.
struct ToolbarCancelButton: View {
    private let title: Text
    private let action: () -> Void

    init(_ titleKey: LocalizedStringKey = "Cancel", action: @escaping () -> Void) {
        title = Text(titleKey)
        self.action = action
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) {
        self.title = Text(title)
        self.action = action
    }

    /// For a title read from a table other than the default one.
    init(title: Text, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .cancel, action: action)
                .accessibilityLabel(title)
                // Monochrome like every chrome glyph: the accent is the
                // confirming button's (DESIGN.md §10.6).
                .tint(.primary)
        } else {
            Button(role: .cancel, action: action) { title }
        }
    }
}

/// A sheet's or cover's confirming action — Done, Save, Upload. From iOS 26
/// it is the system's ✓ (`ButtonRole.confirm`), with the verb as its
/// VoiceOver label; earlier iOS keeps the word.
struct ToolbarConfirmButton: View {
    private let title: Text
    private let action: () -> Void

    init(_ titleKey: LocalizedStringKey, action: @escaping () -> Void) {
        title = Text(titleKey)
        self.action = action
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) {
        self.title = Text(title)
        self.action = action
    }

    /// For a title read from a table other than the default one.
    init(title: Text, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .confirm, action: action)
                .accessibilityLabel(title)
        } else {
            Button(action: action) { title }
        }
    }
}
