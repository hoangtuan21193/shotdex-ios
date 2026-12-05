import SwiftUI

/// Collections → Network: one folder on a server (FS-17.04).
struct ServerShortcutRoute: Hashable {
    let id: String
}

/// A Network tile: the album tile's shape and title band, the cover kept on
/// this device, and a server glyph top-right that says "folder on a
/// server", not "album" (FS-17.04 §2).
struct NetworkShortcutTile: View {
    @Environment(\.theme) private var theme
    let shortcut: ServerShortcut
    let connectionName: String

    var body: some View {
        AlbumCoverTile(
            title: shortcut.name,
            accessibilityLabel: String(localized: "\(shortcut.name), folder on \(connectionName)", comment: "VoiceOver label for a Network tile in Collections"),
            needsScrim: shortcut.coverJPEG != nil
        ) {
            AlbumCoverWell(image: shortcut.coverJPEG.flatMap(UIImage.init(data:)), systemImage: "folder")
                .overlay(alignment: .topTrailing) {
                    // The album tile's badge: same disc, same corner inset.
                    IconDisc("externaldrive.connected.to.line.below", side: ShotDexAlbumToken.badgeSide,
                             font: .system(size: 11, weight: .semibold), fill: theme.overlayPill)
                        .padding(AppTheme.Spacing.sm)
                }
        }
    }
}
