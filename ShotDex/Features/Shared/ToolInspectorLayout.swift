#if os(iOS)
import SwiftUI
import UIKit

/// FS-21 K8 (plan task 50): a tier-D tool in the iPad frame — Resize and
/// Compress Videos now; Collage, its export and Combine Photos next — is one
/// layout. The work fills the leading side; the inspector is a 360pt column
/// on the right, in portrait as in landscape (FS-21.02b §2: never a sheet);
/// the main action sits on the toolbar's trailing edge, in sight at any
/// window height (NF-05 §4) instead of pinned under a column that scrolls.
/// The phone layout (every iPhone, the Duo) keeps its own: see
/// `ShellLayout.toolInspectorIsColumn`.
struct ToolInspectorLayout<Content: View, Inspector: View>: View {
    @Environment(\.theme) private var theme
    var isInspectorShown = true
    /// Around the inspector's content. Collage's panels carry their own
    /// 16pt margins (they are the phone's panels too), so it passes 0.
    var inspectorPadding: CGFloat = AppTheme.Spacing.lg
    @ViewBuilder var content: Content
    @ViewBuilder var inspector: Inspector

    var body: some View {
        HStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if isInspectorShown {
                ScrollView {
                    inspector
                        .padding(inspectorPadding)
                }
                .scrollDismissesKeyboard(.interactively)
                .frame(width: ShellLayout.inspectorWidth)
                // One named region VoiceOver can jump to (the rotor's
                // containers), as the Library's and the viewer's inspectors.
                .accessibilityElement(children: .contain)
                .accessibilityLabel(String(localized: "Inspector", comment: "VoiceOver: the settings column at the right of a tool or window"))
                // The column runs up behind the toolbar (boards `IP_Compress`,
                // `IP_VideoCompress`): its main action reads as the column's.
                .background(theme.tools.panelSolid.ignoresSafeArea(edges: .vertical))
                .overlay(alignment: .leading) {
                    Hairline(.panelEdge, axis: .vertical).ignoresSafeArea(edges: .vertical)
                }
                .transition(.move(edge: .trailing))
            }
        }
        .animation(EditorTheme.animation, value: isInspectorShown)
    }
}

enum ToolInspectorFrame {
    /// Whether a tool `width` wide uses `ToolInspectorLayout`: an iPad
    /// window the frame would hold (700pt and up, portrait included).
    static func applies(toWidth width: CGFloat) -> Bool {
        let idiom: ShellLayout.Idiom = UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        return width > 0 && ShellLayout.resolve(windowWidth: width, idiom: idiom).toolInspectorIsColumn
    }
}

/// Hide Inspector / Show Inspector on a tool's toolbar, as the Library's
/// and the viewer's (`sidebar.trailing`); ⌥⌘I as the menu bar's row.
struct ToolInspectorToggle: View {
    @Binding var isShown: Bool

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: "sidebar.trailing")
        }
        .tint(.white)
        .keyboardShortcut(AppCommand.toggleInspector.key?.keyboardShortcut)
        .accessibilityLabel(AppCommand.toggleInspector.title(shown: isShown))
    }
}

/// The tool's one accent button on the toolbar (DESIGN.md §10: a filled
/// control with words is `accentFill` under `onAccentFill`; tier D's is the
/// icon amber under black). Its words say the whole job ("Resize 8 Photos
/// and Delete Originals").
struct ToolPrimaryToolbarButton: View {
    @Environment(\.theme) private var theme
    let title: String
    /// What the toolbar shows at accessibility text sizes, where the whole
    /// sentence would lose its end ("…and Delete Originals") to the tail;
    /// VoiceOver still reads `title`.
    var shortTitle: String? = nil
    var isEnabled = true
    /// Deletes or replaces something: no bare Return (HIG — a destructive
    /// action is never the default).
    var isDestructive = false
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let button = Button(action: action) {
            Text(dynamicTypeSize.isAccessibilitySize ? (shortTitle ?? title) : title)
                .fontWeight(.semibold)
                // Two lines at accessibility sizes when no short title can
                // say the whole job ("…and Delete Originals" must show).
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .foregroundStyle(isEnabled ? theme.onAccentFill : theme.tools.dimText)
        }
        .tint(theme.accentFill)
        .disabled(!isEnabled)
        .keyboardShortcut(isDestructive ? nil : .defaultAction)
        .accessibilityLabel(title)
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }
}
#endif
