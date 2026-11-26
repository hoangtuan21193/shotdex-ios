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
    /// Start Slideshow: the Viewer's own slideshow (row 28h moves it to the
    /// external screen with the presenter view).
    let onStartSlideshow: () -> Void

    @Environment(ExternalDisplayModel.self) private var model
    @AppStorage(SettingsKeys.externalDisplayShowsInfo) private var showsInfo = false
    @AppStorage(SettingsKeys.externalDisplayMatchesZoom) private var matchesZoom = true

    var body: some View {
        Menu {
            ForEach(Array(ExternalDisplayMenuItem.sections.enumerated()), id: \.offset) { index, section in
                if index == 0 {
                    Section {
                        rows(section)
                    } header: {
                        Text(header)
                    }
                } else {
                    Section { rows(section) }
                }
            }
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
            case .blankDisplay:
                // Key B is the Viewer's hidden key button (one binding): a
                // system menu draws no hint for a bare key anyway.
                Toggle(isOn: Binding(get: { model.isBlank }, set: { model.isBlank = $0 })) { Text(item.title) }
            }
        }
    }

    /// "External Display · 3840 × 2160": the display's native pixels.
    private var header: String {
        guard let pixels = model.display?.pixelSize else {
            return String(localized: "External Display", comment: "iPad viewer toolbar: the menu of what the external screen shows")
        }
        // Digits as the board writes them (3840 × 2160), no group separator.
        let width = String(Int(pixels.width.rounded()))
        let height = String(Int(pixels.height.rounded()))
        // Two lines on purpose: the system menu is 224pt wide, and the board's
        // one line "External Display · 3840 × 2160" broke inside the number.
        return String(localized: "External Display\n\(width) × \(height)",
                      comment: "External Display menu header: the name, then on a second line the display's resolution in pixels, e.g. 3840 × 2160")
    }
}

extension ExternalDisplayMenuItem {
    /// The row's words. The zoom item names the device in hand (FS-26 §5,
    /// row 28c): `Match iPad Zoom` on iPad, `Match iPhone Zoom` on iPhone and
    /// the Duo — one item, one setting key.
    var title: String {
        switch self {
        case .showInfo:
            String(localized: "Show Info", comment: "External Display menu: show the camera line under the photo on the external screen")
        case .matchZoom:
            UIDevice.current.userInterfaceIdiom == .pad
                ? String(localized: "Match iPad Zoom", comment: "External Display menu: the external screen shows the part of the photo the iPad is zoomed into")
                : String(localized: "Match iPhone Zoom", comment: "External Display menu: the external screen shows the part of the photo the iPhone is zoomed into")
        case .startSlideshow:
            String(localized: "Start Slideshow", comment: "External Display menu: start a slideshow from this photo")
        case .blankDisplay:
            String(localized: "Blank Display", comment: "External Display menu and key B: turn the external screen black, or show the photo again")
        }
    }
}

/// The status pill over the Viewer's stage, under the toolbar (FS-26 §5,
/// board `IP_ExternalDisplay`): `On External Display`, or `External Display
/// Blank`. 32pt, glass like the toolbar's capsules; it goes with the chrome.
struct ExternalDisplayStatusPill: View {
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
                 : String(localized: "On External Display", comment: "Viewer status pill: the photo is shown on the external screen"))
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(1)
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
        .accessibilityLabel(Self.statusText(isBlank: blank))
    }

    static let height: CGFloat = 32

    /// What VoiceOver reads for the pill and the button's value.
    static func statusText(isBlank: Bool) -> String {
        isBlank
            ? String(localized: "External display is blank", comment: "VoiceOver: the external screen is black")
            : String(localized: "Showing on external display", comment: "VoiceOver: the photo is shown on the external screen")
    }
}
