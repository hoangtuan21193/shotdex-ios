import Photos
import SwiftUI

/// A pending "Add to Collection" request — the photos to add, wrapped so a
/// screen can drive the sheet with `.sheet(item:)`. `photoIds` is every
/// photo, `assets` only those with a Photos copy (FS-19.05 §6).
struct AddToCollectionPresentation: Identifiable {
    let id = UUID()
    let photoIds: [String]
    let assets: [PHAsset]

    init(assets: [PHAsset]) {
        self.photoIds = assets.map(\.localIdentifier)
        self.assets = assets
    }

    /// Photos from any source: a photo only in a folder or on a server has
    /// no asset, and only a ShotDex album can take it.
    init(photoIds: [String]) {
        self.photoIds = photoIds
        self.assets = PhotoLibraryService.fetchAssets(ids: photoIds)
    }
}

/// Album picker for the selection ⋯ menu's "Add to Collection" (board
/// `PH_AddToAlbum`, FS-19.05 §6, AC-61). New Album…, then the ShotDex albums
/// (any source), then the user's Photos albums (smart/shared excluded). A
/// Photos album holds only Photos Library items, so its rows are dimmed when
/// any chosen photo has no Photos copy — adding would quietly leave those
/// out. Adding a photo already in an album is a harmless no-op on both kinds.
struct AddToCollectionSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppDependencies.self) private var dependencies

    let photoIds: [String]
    let assets: [PHAsset]
    let photoLibrary: PhotoLibraryService
    /// Called after a successful add so the host can leave selection mode.
    var onAdded: () -> Void

    init(photoIds: [String]? = nil, assets: [PHAsset], photoLibrary: PhotoLibraryService, onAdded: @escaping () -> Void) {
        self.photoIds = photoIds ?? assets.map(\.localIdentifier)
        self.assets = assets
        self.photoLibrary = photoLibrary
        self.onAdded = onAdded
    }

    @State private var albums: [PHAssetCollection] = []
    @State private var shotDexAlbums: [ShotDexAlbumStore.Album] = []
    @State private var newAlbumKind: ShotDexAlbumStore.NewAlbumKind = .photos
    /// Chosen photos with no Photos copy: while any, Photos albums are dimmed.
    @State private var outsidePhotosCount = 0
    @State private var hasLoaded = false
    @State private var isBusy = false
    @State private var isNamingNewAlbum = false
    @State private var newAlbumName = ""
    @State private var errorMessage: String?

    private var store: ShotDexAlbumStore { ShotDexAlbumStore(database: dependencies.database) }

    /// Once there is a ShotDex album, or New Album would make one, the two
    /// kinds are named apart; a Photos-only library reads as before.
    private var namesKinds: Bool { newAlbumKind == .shotDex || !shotDexAlbums.isEmpty }

    private var photosAlbumsUnavailable: Bool { outsidePhotosCount > 0 || assets.isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        newAlbumName = ""
                        isNamingNewAlbum = true
                    } label: {
                        Label("New Album…", systemImage: "plus.rectangle.on.rectangle")
                    }
                    .disabled(isBusy || (newAlbumKind == .photos && assets.isEmpty))
                } footer: {
                    if newAlbumKind == .shotDex {
                        Text(Self.newAlbumFooter)
                    } else if assets.isEmpty {
                        Text(ShotDexAlbumStore.photosAlbumLimit)
                    }
                }

                if !shotDexAlbums.isEmpty {
                    TitledSection(String(localized: "ShotDex Albums", comment: "Add to Collection: albums ShotDex keeps, holding photos from any source")) {
                        ForEach(shotDexAlbums) { album in
                            Button {
                                add(toShotDexAlbum: album.id)
                            } label: {
                                row(title: album.name, count: album.count, systemImage: Self.shotDexAlbumSymbol)
                            }
                            .disabled(isBusy)
                            .accessibilityLabel(String(localized: "\(album.name), ShotDex album, \(album.count) photos",
                                                       comment: "VoiceOver: a ShotDex album row in Add to Collection"))
                        }
                    }
                }

                if albums.isEmpty && shotDexAlbums.isEmpty && hasLoaded {
                    Section {
                        Text("No albums yet. Create one to add these photos.")
                            .foregroundStyle(.secondary)
                    }
                } else if !albums.isEmpty {
                    Section {
                        ForEach(albums, id: \.localIdentifier) { album in
                            Button {
                                add(to: album)
                            } label: {
                                row(title: album.localizedTitle ?? "Untitled",
                                    count: album.estimatedAssetCount == NSNotFound ? nil : album.estimatedAssetCount,
                                    systemImage: "rectangle.stack",
                                    isDimmed: photosAlbumsUnavailable)
                            }
                            .disabled(isBusy || photosAlbumsUnavailable)
                        }
                    } header: {
                        ListSectionHeader(Text(namesKinds
                             ? String(localized: "Photos Albums", comment: "Add to Collection: albums of the Photos app")
                             : String(localized: "Your Albums")))
                    } footer: {
                        if photosAlbumsUnavailable {
                            Text(ShotDexAlbumStore.photosAlbumLimit)
                        }
                    }
                }
            }
            .themedList()
            .navigationTitle("Add to Collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                .prefersVerticalBar()
                if isBusy {
                    ToolbarItem(placement: .topBarTrailing) { ProgressView().progressTint() }
                    .prefersVerticalBar()
                }
            }
            .overlay {
                if !hasLoaded { ProgressView().progressTint() }
            }
            .alert("New Album", isPresented: $isNamingNewAlbum) {
                TextField("Album Name", text: $newAlbumName)
                Button("Cancel", role: .cancel) {}
                Button("Create") { createAlbum() }
                    .disabled(newAlbumName.trimmingCharacters(in: .whitespaces).isEmpty)
            } message: {
                Text("These \(photoIds.count) photos will be added to the new album.")
            }
            .alert(
                "Couldn't Add to Collection",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .task {
            guard !hasLoaded else { return }
            albums = PhotoLibraryService.fetchUserAlbums()
            shotDexAlbums = (try? store.albums()) ?? []
            newAlbumKind = (try? store.newAlbumKind()) ?? .photos
            outsidePhotosCount = (try? store.photosOnlyOutside(photoIds).count) ?? 0
            hasLoaded = true
        }
    }

    /// Tinted glyph, name in the label colour, count in secondary (board
    /// `PH_AddToAlbum`); a row that cannot take these photos is drawn at
    /// 38% — a disabled list button alone keeps its name black.
    private func row(title: String, count: Int?, systemImage: String, isDimmed: Bool = false) -> some View {
        HStack {
            Label {
                Text(title).foregroundStyle(theme.textPrimary)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(.tint)
            }
            Spacer()
            if let count {
                Text(count.formatted())
                    .font(theme.label(.subheadline))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .opacity(isDimmed ? 0.38 : 1)
    }

    /// The glyph of a ShotDex album, here and on its Collections tile.
    static let shotDexAlbumSymbol = "square.on.square"

    static let newAlbumFooter = String(
        localized: "New albums are ShotDex albums: they hold photos from any source and are not added to the Photos app.",
        comment: "Add to Collection: footer under New Album once the library has a source besides Photos")

    private func add(to album: PHAssetCollection) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await photoLibrary.addAssets(assets, to: album)
                finish(count: assets.count, album: album.localizedTitle)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func add(toShotDexAlbum albumId: String) {
        guard !isBusy else { return }
        do {
            // Only the photos not in it yet: the toast counts what landed.
            let added = try store.addNew(photoIds: photoIds, to: albumId)
            // `addNew` adds nothing to an album deleted meanwhile; saying
            // "already in the album" then would be false.
            if added.isEmpty, try !store.albums().contains(where: { $0.id == albumId }) {
                errorMessage = Self.albumGone
                return
            }
            finish(count: added.count, album: shotDexAlbums.first { $0.id == albumId }?.name)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createAlbum() {
        let name = newAlbumName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isBusy else { return }
        if newAlbumKind == .shotDex {
            do {
                try store.create(name: name, adding: photoIds)
                finish(count: photoIds.count, album: name)
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let album = try await photoLibrary.createAlbum(named: name)
                try await photoLibrary.addAssets(assets, to: album)
                finish(count: assets.count, album: name)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Closes the sheet and says where the photos went: the grid shows no
    /// trace of an add, and the selection it came from is gone.
    private func finish(count: Int, album: String?) {
        onAdded()
        dismiss()
        // Longer than a plain line's 1.6 s: the sheet's slide away eats the
        // first third of a second (DESIGN.md §ActionToast).
        dependencies.banner.show(Self.addedBanner(count: count, album: album), readingTime: Self.toastReadingTime)
    }

    static let toastReadingTime: Duration = .milliseconds(2500)

    static let albumGone = String(localized: "That album was deleted. Nothing was added.",
                                  comment: "Add to Collection: the chosen ShotDex album was deleted before the add")

    /// "Added 3 photos to “Kyoto”" — the toast after an add (AC-61). A
    /// ShotDex album counts the photos new to it; a Photos album counts the
    /// selection (PhotoKit skips members silently and reports nothing).
    /// Zero: every photo was in that ShotDex album already.
    static func addedBanner(count: Int, album: String?, locale: Locale = .current) -> String {
        if count == 0 {
            // The Mac's words for the same no-op (AlbumDropPlan).
            return String(localized: "These photos are already in the album.", locale: locale,
                          comment: "Every chosen photo is already in the album — a Mac sidebar drop or iOS Add to Collection")
        }
        guard let album, !album.isEmpty else {
            return String(localized: "Added \(count) photos to the album", locale: locale,
                          comment: "Toast after Add to Collection when the album has no name (plural on photos)")
        }
        return String(localized: "Added \(count) photos to “\(album)”", locale: locale,
                      comment: "Toast after Add to Collection: how many photos went into which album (plural on photos)")
    }
}
