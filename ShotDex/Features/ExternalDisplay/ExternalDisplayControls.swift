import SwiftUI
import UIKit

/// The External Display button and its menu on the Viewer's toolbar
/// (FS-26 §5, board `IP_ExternalDisplay` state `menu`), shown only while a
/// display shows ShotDex. Pressed (the grey disc of Hide Inspector) the
/// whole time, blank included (board).
struct ExternalDisplayMenuButton: View {
    /// The capsule's glyph width and its pressed disc (the Viewer's).
    let glyphWidth: CGFloat
    let pressedDiscSide: CGFloat
    /// Off with fewer than two photos, as ⋯ › Slideshow.
    let canStartSlideshow: Bool
    /// Start Slideshow: the Viewer's own slideshow (row 28h moves it to the
    /// external screen with the presenter view).
    let onStartSlideshow: () -> Void

    @Environment(ExternalDisplayModel.self) private var model

    var body: some View {
        Menu {
            ExternalDisplayMenuRows(header: header, canStartSlideshow: canStartSlideshow,
                                    onStartSlideshow: onStartSlideshow)
        } label: {
            Image(systemName: "display")
                .frame(minWidth: glyphWidth)
                // Pressed while a display shows ShotDex, blank or not (board
                // `IP_ExternalDisplay` states showing and blank); the pill
                // and the value say which.
                .background {
                    Circle().fill(Color(.tertiarySystemFill))
                        .frame(width: pressedDiscSide, height: pressedDiscSide)
                }
        }
        .tint(.primary)
        .accessibilityLabel(Text("External Display", comment: "iPad viewer toolbar: the menu of what the external screen shows"))
        .accessibilityValue(ExternalDisplayStatusPill.statusText(isBlank: model.isBlank))
        .help(Text("External Display", comment: "iPad viewer toolbar: the menu of what the external screen shows"))
    }

    /// "External Display · 3840 × 2160": the display's native pixels.
    private var header: Text {
        guard let size = ExternalDisplayMenuRows.pixelText(model.display) else {
            return Text("External Display", comment: "iPad viewer toolbar: the menu of what the external screen shows")
        }
        // Two lines on purpose: the system menu is 224pt wide, and the board's
        // one line "External Display · 3840 × 2160" broke inside the number.
        return Text(String(localized: "External Display\n\(size.width) × \(size.height)",
                           comment: "External Display menu header: the name, then on a second line the display's resolution in pixels, e.g. 3840 × 2160"))
    }
}

/// The rows of the External Display menu, from the one list every device
/// shares (`ExternalDisplayMenuItem.sections`, AC-16): the iPad toolbar
/// menu and the phone's ⋯ › External Display submenu draw this view, so a
/// row added to the list reaches both. Toggles change the one setting key
/// of their row (`settingsKey`); Blank Display is the session's switch.
struct ExternalDisplayMenuRows: View {
    /// The name and the display's size on iPad; the size alone in the
    /// phone's submenu, whose title is already the name.
    let header: Text?
    /// The header goes over the last group instead of the first: a menu the
    /// system opens upward from a bottom bar is drawn upside down, groups and
    /// rows reversed with each header kept over its own group — so the last
    /// group's header is the one that ends up on top.
    var headerOnLastGroup = false
    /// Off with fewer than two photos (the slideshow needs two), as ⋯ ›
    /// Slideshow is.
    let canStartSlideshow: Bool
    let onStartSlideshow: () -> Void

    @Environment(ExternalDisplayModel.self) private var model
    @AppStorage(SettingsKeys.externalDisplayShowsInfo) private var showsInfo = false
    @AppStorage(SettingsKeys.externalDisplayMatchesZoom) private var matchesZoom = true

    var body: some View {
        let headed = headerOnLastGroup ? ExternalDisplayMenuItem.sections.count - 1 : 0
        ForEach(Array(ExternalDisplayMenuItem.sections.enumerated()), id: \.offset) { index, section in
            if index == headed, let header {
                Section {
                    rows(section)
                } header: {
                    header
                }
            } else {
                Section { rows(section) }
            }
        }
    }

    @ViewBuilder
    private func rows(_ items: [ExternalDisplayMenuItem]) -> some View {
        ForEach(items, id: \.self) { item in
            switch item {
            case .showInfo:
                Toggle(isOn: $showsInfo) { Text(item.title) }
            case .matchZoom:
                Toggle(isOn: $matchesZoom) { Text(item.title) }
            case .startSlideshow:
                Button(item.title, action: onStartSlideshow)
                    .disabled(!canStartSlideshow)
            case .blankDisplay:
                // Key B is the Viewer's hidden key button (one binding): a
                // system menu draws no hint for a bare key anyway.
                Toggle(isOn: Binding(get: { model.isBlank }, set: { model.isBlank = $0 })) { Text(item.title) }
            }
        }
    }

    /// The display's native pixels as the boards write them (3840 × 2160):
    /// digits with no group separator.
    static func pixelText(_ display: ExternalDisplayModel.Display?) -> (width: String, height: String)? {
        guard let pixels = display?.pixelSize, pixels.width > 0, pixels.height > 0 else { return nil }
        return (String(Int(pixels.width.rounded())), String(Int(pixels.height.rounded())))
    }
}

/// ⋯ › External Display on a cover Viewer — iPhone, the Duo, an iPad viewer
/// outside the frame (FS-26 §5, boards `PH_ExternalDisplay` /
/// `DI_ExternalDisplay` state `submenu`): a row right under Slideshow that
/// opens the same rows as the iPad's toolbar menu. The ⋯ sits in the bottom
/// bar on every cover, so the system always opens it upward and draws it
/// upside down (`menuOrder(.fixed)` is not honoured on a submenu, and a
/// submenu row shows no subtitle): the size header rides on the last group to
/// end up on top, as the board has it.
struct ExternalDisplaySubmenu: View {
    let canStartSlideshow: Bool
    let onStartSlideshow: () -> Void

    @Environment(ExternalDisplayModel.self) private var model

    var body: some View {
        Menu {
            ExternalDisplayMenuRows(header: sizeHeader, headerOnLastGroup: true,
                                    canStartSlideshow: canStartSlideshow, onStartSlideshow: onStartSlideshow)
        } label: {
            Label {
                Text("External Display", comment: "iPad viewer toolbar: the menu of what the external screen shows")
            } icon: {
                Image(systemName: "display")
            }
        }
        .accessibilityValue(ExternalDisplayStatusPill.statusText(isBlank: model.isBlank))
    }

    private var sizeHeader: Text? {
        ExternalDisplayMenuRows.pixelText(model.display).map { Text(verbatim: "\($0.width) × \($0.height)") }
    }
}

extension ExternalDisplayMenuItem {
    /// The row's words on the device in hand (`title(on:)`).
    @MainActor var title: String { title(on: .current) }
}

extension ExternalDisplayHandset {
    /// The iPhone Duo reports `.phone`: it is an iPhone (FS-26 §5).
    @MainActor static var current: ExternalDisplayHandset {
        UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
    }
}

/// The status pill over the Viewer's stage, under the toolbar (FS-26 §5,
/// board `IP_ExternalDisplay`): `On External Display`, or `External Display
/// Blank`. 32pt, glass like the toolbar's capsules; it goes with the chrome.
struct ExternalDisplayStatusPill: View {
    /// The Viewer's clip plays on the external screen (FS-26 §4 video row):
    /// the phone shows only its still, so the pill says where it plays.
    var playsVideo = false

    @Environment(ExternalDisplayModel.self) private var model

    var body: some View {
        let blank = model.isBlank
        HStack(spacing: AppTheme.Spacing.sm) {
            Image(systemName: "display")
                .font(.subheadline.weight(.medium))
                .accessibilityHidden(true)
                .foregroundStyle(blank ? AnyShapeStyle(.secondary) : AnyShapeStyle(AppAccent.color))
            Text(blank
                 ? String(localized: "External Display Blank", comment: "Viewer status pill: the external screen is black (Blank Display)")
                 : playsVideo
                    ? String(localized: "Playing on External Display", comment: "Viewer status pill: the video plays on the external screen; the phone shows its still")
                    : String(localized: "On External Display", comment: "Viewer status pill: the photo is shown on the external screen"))
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(1)
                // The longest line ("Playing on External Display") at the
                // first accessibility size on a 402pt phone shrinks a little
                // rather than cut.
                .minimumScaleFactor(0.75)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(minHeight: Self.height)
        .glassBackground(Capsule())
        // Chrome over the photo: grows with the text up to the first
        // accessibility size, never past one line (the label is in the
        // toolbar button's value too, at any size).
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.statusText(isBlank: blank, playsVideo: playsVideo))
    }

    static let height: CGFloat = 32

    /// What VoiceOver reads for the pill and the button's value.
    static func statusText(isBlank: Bool, playsVideo: Bool = false) -> String {
        if isBlank {
            return String(localized: "External display is blank", comment: "VoiceOver: the external screen is black")
        }
        return playsVideo
            ? String(localized: "Playing on external display", comment: "VoiceOver: the video plays on the external screen, the phone shows its still")
            : String(localized: "Showing on external display", comment: "VoiceOver: the photo is shown on the external screen")
    }
}

/// The Blank Display key where a tier-D tool has no External Display menu —
/// ⇧B in the Editor (B is its Compare) and bare B in the Video Studio: one
/// name per state, one action, one announcement (FS-26 §5, AC-20). The tools
/// add no button for it.
@MainActor
enum ExternalDisplayBlankKey {
    /// The key's name in the ⌘ list: what it does next.
    static func title(isBlank: Bool) -> String {
        isBlank
            ? String(localized: "Show External Display",
                     comment: "Keyboard shortcut (⇧B in the photo editor, B in the Video Studio) while the external display is blank: show the picture on it again")
            : ExternalDisplayMenuItem.blankDisplay.title
    }

    /// Blank or show again, and say which (VoiceOver). `playsVideo`: the
    /// tool projects moving pictures (the Video Studio), so showing again
    /// reads "Playing on external display".
    static func toggle(_ model: ExternalDisplayModel, playsVideo: Bool = false) {
        model.toggleBlank()
        AccessibilityNotification.Announcement(
            ExternalDisplayStatusPill.statusText(isBlank: model.isBlank, playsVideo: playsVideo)
        ).post()
    }
}

extension View {
    /// `External Display Disconnected` (FS-26 §6; boards `IP_ExternalDisplay`,
    /// `PH_ExternalDisplay`, `DI_ExternalDisplay` state `disconnected`): an
    /// ActionToast centred at the top, `top` points under the safe area, for
    /// four seconds. Every full-screen surface hosts it; only the one on top
    /// draws it (a cover keeps the hosts under it alive). The model reads it
    /// to VoiceOver once, whichever host draws it.
    func externalDisplayDisconnectToast(top: CGFloat, dark: Bool = false) -> some View {
        modifier(ExternalDisplayDisconnectToastHost(top: top, dark: dark))
    }
}

private struct ExternalDisplayDisconnectToastHost: ViewModifier {
    let top: CGFloat
    let dark: Bool
    @Environment(ExternalDisplayModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if model.isDisconnectToastShown, model.isTopToastHost(id) {
                    ActionToast(text: ExternalDisplayModel.disconnectedText, dark: dark,
                                systemImage: "display.trianglebadge.exclamationmark")
                        .fixedSize()
                        .padding(.top, top)
                        // Centred on the screen, not between side insets (the
                        // Duo inner display keeps its status column trailing).
                        .frame(maxWidth: .infinity)
                        .ignoresSafeArea(.container, edges: .horizontal)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(AppTheme.Motion.standard, value: model.isDisconnectToastShown)
            .onAppear { model.appearToastHost(id) }
            .onDisappear { model.disappearToastHost(id) }
    }
}
