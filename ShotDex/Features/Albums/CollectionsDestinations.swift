import SwiftUI

/// Every screen the Collections and Utilities tabs push, registered once and
/// applied to both stacks. The two tabs share pinned tools (a pinned Places
/// opens from Collections) and Shortcut routes, so a destination added to
/// one and forgotten on the other would be a dead link.
struct CollectionsDestinations: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies
    let model: AlbumsModel
    let isLibraryIndexing: Bool
    /// Read on the page that registers the destinations, where the frame's
    /// flag is set, and handed to each pushed screen: a screen pushed from
    /// the Utilities or Collections page did not get it from the frame's
    /// stack (row 22c5, measured: Backup drew the phone's centred title and
    /// `+` in the frame, where board `IP_Backup` draws its own title on the
    /// left and a worded New Backup).
    @Environment(\.isInShellFrame) private var isInShellFrame

    func body(content: Content) -> some View {
        content
            .navigationDestination(for: AlbumItem.ID.self) { albumId in
                framed {
                    if let album = model.albums.first(where: { $0.id == albumId }) {
                        AlbumDetailScreen(album: album)
                    }
                }
            }
            .navigationDestination(for: OnThisDayDestination.self) { destination in
                framed {
                    OnThisDayScreen(initialDate: destination.date ?? .now)
                }
            }
            .navigationDestination(for: SmartAlbumDestination.self) { destination in
                framed {
                    if let item = model.smartQueryAlbums.first(where: { $0.album.id == destination.id }) {
                        SmartAlbumDetailScreen(album: item.album)
                    }
                }
            }
            .navigationDestination(for: ShotDexAlbumDestination.self) { destination in
                framed {
                    ShotDexAlbumScreen(albumId: destination.id)
                }
            }
            .navigationDestination(for: HiddenPhotosDestination.self) { _ in
                framed {
                    HiddenPhotosScreen()
                }
            }
            .navigationDestination(for: DuplicatesDestination.self) { _ in
                framed {
                    DuplicatesScreen()
                }
            }
            .navigationDestination(for: EventAlbumsDestination.self) { _ in
                framed {
                    EventAlbumsScreen()
                }
            }
            .navigationDestination(for: BackupScreenDestination.self) { _ in
                framed {
                    BackupListScreen()
                }
            }
            .navigationDestination(for: UploadedToServerDestination.self) { _ in
                framed {
                    UploadedToServerScreen()
                }
            }
            .navigationDestination(for: OnServerDestination.self) { _ in
                framed {
                    OnServerScreen()
                }
            }
            .navigationDestination(for: OnCloudDestination.self) { _ in
                framed {
                    OnCloudScreen()
                }
            }
            .navigationDestination(for: ServerShortcutRoute.self) { route in
                framed {
                    if let shortcut = dependencies.serverShortcuts.shortcuts.first(where: { $0.id == route.id }),
                       let server = dependencies.fileServerCatalog.servers.first(where: { $0.id == shortcut.serverId }) {
                        ServerBrowserHost(server: server, start: shortcut.path)
                    } else {
                        ThemeEmptyState("Folder Removed", systemImage: "folder")
                    }
                }
            }
            .navigationDestination(for: StatisticsDestination.self) { _ in
                framed {
                    StatisticsScreen(isIndexing: isLibraryIndexing)
                }
            }
            .navigationDestination(for: CreationsDestination.self) { destination in
                framed {
                    CreationsScreen(kind: destination.kind)
                }
            }
            .navigationDestination(for: OnThisIPhoneDestination.self) { _ in
                framed {
                    OnThisIPhoneScreen()
                }
            }
            .navigationDestination(for: WidgetLibraryDestination.self) { _ in
                framed {
                    WidgetLibraryScreen()
                }
            }
            .navigationDestination(for: WidgetEditorDestination.self) { destination in
                framed {
                    PhotoWidgetSettingsScreen(designId: destination.id, picksPhotoAtFirst: destination.picksPhoto)
                }
            }
    }

    /// A pushed screen, told it is in the iPad frame when the page is. Only
    /// the flag (toolbar layout, selection on the toolbar): `\.shellContext`
    /// stays a root's, so a photo opened from a pushed grid still opens as a
    /// cover rather than the frame's pushed viewer — widening that is its
    /// own change (row 22c5 review), not board parity.
    private func framed<Screen: View>(@ViewBuilder _ screen: () -> Screen) -> some View {
        screen().environment(\.isInShellFrame, isInShellFrame)
    }
}

extension View {
    func collectionsDestinations(model: AlbumsModel, isLibraryIndexing: Bool) -> some View {
        modifier(CollectionsDestinations(model: model, isLibraryIndexing: isLibraryIndexing))
    }
}
