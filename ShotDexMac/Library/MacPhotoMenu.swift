import AppKit
import GRDB
import Photos
import Quartz

/// The right-click menu on photos (board `MAC_ContextMenu`, FS-18.01b §4),
/// for the grid and the list alike: no shortcut column, rows that cannot
/// apply are left out. Built from one small read of where the photos live
/// (Photos, a folder, a server) and acts on the ids it was opened for.
///
/// Open, Get Info and Export come with their own screens (the viewer, the
/// inspector, the export sheet) and are not on it yet.
@MainActor
@Observable
final class MacPhotoMenu: NSObject {
    @ObservationIgnored let dependencies: MacDependencies
    /// Move to Trash asked for these: the window runs its delete flow
    /// (`MacPhotoMenuHost`), which shows the prompts.
    var trashRequest: [String]?
    /// New Album… (empty) or New Album with Selection: the window asks for
    /// a name.
    var albumRequest: MacAlbumRequest?
    /// Why an album or favorite change did not happen: the window says it.
    var failure: String?
    /// Keep on This Mac… asked for these: the window shows its sheet (`MacPhotoMenuHost`).
    var keepRequest: MacKeepRequest?
    /// File › Save and Export… asked for a photo: the window shows its sheet (`MacPhotoMenuHost`).
    var exportRequest: MacExportModel?
    @ObservationIgnored private var isOpeningExport = false

    /// Save and Export… on one photo. A video has nothing it can write, and says so.
    func export(_ id: String) {
        guard exportRequest == nil, !isOpeningExport else { NSSound.beep(); return }
        isOpeningExport = true
        Task {
            defer { isOpeningExport = false }
            guard let model = await MacExportModel.make(photoId: id, dependencies: dependencies) else {
                failure = String(localized: "Save and Export works on photos. Videos can’t be exported here.",
                                 comment: "Mac: File › Save and Export… on a video")
                return
            }
            exportRequest = model
        }
    }

    /// Bumped when stars, flags or favorites changed: the list reads its
    /// details again.
    private(set) var marksGeneration = 0
    /// The Photos album the window shows, if any: its photos can be taken
    /// out of it, and it is not offered as a place to add them.
    @ObservationIgnored var openAlbumId: String?
    /// The ShotDex album the window shows, if any (FS-19.05 §6): Remove
    /// from Album takes photos out of it, and it is not offered to add to.
    @ObservationIgnored var openShotDexAlbumId: String?
    /// ShotDex's own albums, which hold photos from any source — read off
    /// the main actor whenever their tables change (`followShotDexAlbums`).
    var shotDexAlbums: [ShotDexAlbumStore.Album] = []
    /// What New Album makes: a ShotDex album once a source besides Photos
    /// exists, else a Photos album (as on iOS).
    var newAlbumKind: ShotDexAlbumStore.NewAlbumKind = .photos
    /// Rename… or Delete Album… on a ShotDex album: the window asks.
    var shotDexAlbumToRename: ShotDexAlbumStore.Album?
    var shotDexAlbumToDelete: ShotDexAlbumStore.Album?
    /// Photos whose every copy is on a drive or server not connected.
    @ObservationIgnored var offline: Set<String> = []
    /// Image › Rotate and its Undo (AC-20).
    @ObservationIgnored private(set) lazy var rotator: MacPhotoRotator = {
        let rotator = MacPhotoRotator(dependencies: dependencies)
        rotator.report = { [weak self] in self?.failure = $0 }
        return rotator
    }()
    /// Revert to Original on the viewer's photo: the inspector's and Edit's.
    @ObservationIgnored let revert = MacViewerRevert()
    /// Drags to Finder and other apps (AC-27).
    @ObservationIgnored private(set) lazy var finderDrag: MacFinderDrag = {
        let drag = MacFinderDrag(dependencies: dependencies)
        drag.report = { [weak self] in self?.failure = $0 }
        return drag
    }()

    /// Photos' own albums, read off the main actor when the library changes
    /// — never fetched while the menu opens.
    private(set) var albums: [Album] = []
    @ObservationIgnored private var quickLook: MacQuickLook?
    @ObservationIgnored private var quickLookTask: Task<Void, Never>?
    /// Photos access lets the app list and change albums.
    private var canUseAlbums = false

    /// The photos whose marks the last change touched: the list and tiles
    /// read just these again, not the whole library.
    private(set) var changedIds: [String] = []

    private func changed(_ ids: [String]) {
        changedIds = ids
        marksGeneration += 1
    }

    // MARK: For the inspector

    /// An album can be made or filled: Photos' with full access, ShotDex's always once there is one or a source besides Photos.
    var canAddToAlbums: Bool { canUseAlbums || namesAlbumKinds }
    /// Photos' own albums can be listed and changed.
    var canUsePhotosAlbums: Bool { canUseAlbums }
    /// Once there is a ShotDex album, or New Album would make one, the two
    /// kinds are named apart (board `MAC_ContextMenu`); a Photos-only
    /// library reads as before.
    var namesAlbumKinds: Bool { newAlbumKind == .shotDex || !shotDexAlbums.isEmpty }
    func marksChanged(_ ids: [String]) { changed(ids) }
    func requestAlbum(for ids: [String]) { newAlbum(ids, photosCount: ids.count) }

    func add(ids: [String], toAlbum albumId: String) {
        addToPhotosAlbum(ids, facts: Facts(), albumId: albumId)
    }

    /// Add to Album › a Photos album, from the photo menu or the inspector:
    /// their Photos copies go in, and photos with none are never left out
    /// quietly (FS-19.05 §6) — none in Photos says so (`add(_:toAlbum:)`),
    /// some left out gives the count. Small selections never get here with
    /// such photos: their Photos rows are disabled.
    private func addToPhotosAlbum(_ ids: [String], facts: Facts, albumId: String) {
        Task {
            let resolved = await resolved(facts, ids: ids)
            add(resolved.photosAssetIds, toAlbum: albumId)
            let skipped = ids.count - resolved.photosIds.count
            // All outside Photos: `add` itself says none could go in.
            guard skipped > 0, !resolved.photosIds.isEmpty else { return }
            failure = String(localized: "\(skipped) of these photos aren't in Photos, so they weren't added. \(ShotDexAlbumStore.photosAlbumLimit)",
                             comment: "Mac photo menu: a large selection added to a Photos album; some photos are only in folders or on servers")
        }
    }

    func setFavorite(_ isFavorite: Bool, ids: [String]) {
        setFavorite(isFavorite, ids: ids, facts: Facts())
    }

    func share(_ ids: [String], with service: NSSharingService) {
        Task {
            let facts = await resolved(Facts(), ids: ids)
            let urls = await files(for: ids, facts: facts)
            guard !urls.isEmpty else {
                failure = String(localized: "These photos couldn't be shared — their files are only in the cloud. Open one in the viewer to download it.", comment: "Mac photo menu: Share found no file")
                return
            }
            service.perform(withItems: urls)
            // Albums' Recently Shared: Photos items (their covers come from Photos).
            dependencies.recentActivity.recordShared(facts.photosAssetIds)
        }
    }
    // MARK: For the menu bar (FS-18.01b §2)

    func quickLook(_ ids: [String]) {
        Task { showQuickLook(ids, facts: await resolved(Facts(), ids: ids)) }
    }
    func showInFinder(_ ids: [String]) {
        Task { showInFinder(await resolved(Facts(), ids: ids)) }
    }
    func moveToTrash(_ ids: [String], selection: MixedDeletionPlan.Selection = .photos) {
        trash(ids, selection: selection)
    }
    /// What the last Move to Trash was of: photos, or a culling pass's
    /// Rejected — the prompt's words follow (`Move 120 rejected photos?`).
    @ObservationIgnored private(set) var trashSelection: MixedDeletionPlan.Selection = .photos

    /// Hide asked for: which commands the photos get is read off the main
    /// actor, then the window asks (`MacPhotoMenuHost`).
    var hideRequest: MacHideRequest?
    /// The read behind the last Hide…: a newer one cancels it, so an older
    /// selection's dialog never lands over the newer one.
    @ObservationIgnored private var hideRequestTask: Task<Void, Never>?

    func requestHide(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let service = dependencies.hideService
        hideRequestTask?.cancel()
        hideRequestTask = Task {
            // Unread, nothing is offered: a guess could hide in Photos unasked.
            let photos: [HideCommandPlan.Photo]
            do {
                photos = try await Task.detached(priority: .userInitiated) { try service.photos(ids) }.value
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
                return
            }
            guard !Task.isCancelled else { return }
            hideRequest = MacHideRequest(ids: ids, commands: HideCommandPlan.commands(for: photos),
                                         touchesPhotos: photos.contains(where: \.hasPhotosCopy))
        }
    }

    func hide(_ command: HideCommand, ids: [String], touchesPhotos: Bool, undoManager: UndoManager?) {
        let service = dependencies.hideService
        serially {
            // Chunks commit as they go: what landed shows, even after a failure.
            defer { NotificationCenter.default.post(name: .macHiddenChanged, object: nil) }
            do {
                try await Task.detached(priority: .userInitiated) { try await service.run(command, photoIds: ids) }.value
            } catch {
                self.failure = error.localizedDescription
                return
            }
            // Undo takes back ShotDex's own hiding only: a Photos copy in
            // Photos' Hidden album comes back in the Photos app (the dialog says so).
            if command == .hideInShotDexOnly || !touchesPhotos {
                Self.registerUndo(undoManager, hidden: true, ids: ids, database: self.dependencies.database)
            }
        }
    }

    /// Edit › Undo Hide / Undo Unhide: the opposite write, and its own redo.
    static func registerUndo(_ undoManager: UndoManager?, hidden: Bool, ids: [String], database: AppDatabase) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: MacHideUndoTarget.shared) { _ in
            MainActor.assumeIsolated {
                let store = HiddenCopyStore(database: database)
                Task {
                    try? await Task.detached(priority: .userInitiated) {
                        if hidden { try store.unhide(photoIds: ids) } else { try store.hide(photoIds: ids) }
                    }.value
                    NotificationCenter.default.post(name: .macHiddenChanged, object: nil)
                }
                registerUndo(undoManager, hidden: !hidden, ids: ids, database: database)
            }
        }
        undoManager.setActionName(hidden ? String(localized: "Hide", comment: "Mac: Edit › Undo Hide")
                                         : String(localized: "Unhide", comment: "Mac: Edit › Undo Unhide"))
    }

    func apply(_ mark: MarkKeyAction, to ids: [String]) {
        let marks = dependencies.photoMarks
        serially {
            await marks.apply(mark, to: ids)
            self.changed(ids)
        }
    }

    /// Favorite as the menu's own row reads it: all already favorite turns
    /// them off, anything else turns them on.
    func toggleFavorite(_ ids: [String]) {
        // Read in the chain: ". ." reads the first toggle's result.
        serially {
            let facts = await self.resolved(Facts(), ids: ids)
            var allFavorite = !facts.photosIds.isEmpty && facts.photosIds.allSatisfy(facts.favoriteIds.contains)
            #if DEBUG
            if MacDemoLibrary.isOn { allFavorite = ids.allSatisfy(facts.favoriteIds.contains) }
            #endif
            await self.writeFavorite(!allFavorite, ids: ids, facts: facts)
        }
    }

    /// Image's single keys (FS-18.01b §2): . Favorite, 0–5 stars, P X U
    /// flags. False for any other key, or with a modifier held, so the grid
    /// and list keep their own (arrows, Space, type-to-select).
    func markKey(_ event: NSEvent, ids: [String]) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty, !ids.isEmpty, let key = event.charactersIgnoringModifiers?.first else { return false }
        // A held key marks once, not thirty times a second.
        let isMarkKey = key == "." || MarkKeyCommand.action(for: key) != nil
        if event.isARepeat { return isMarkKey }
        if key == "." {
            toggleFavorite(ids)
            return true
        }
        guard let action = MarkKeyCommand.action(for: key) else { return false }
        apply(action, to: ids)
        return true
    }

    /// Set together, so a later plain Move to Trash never keeps a pass's words.
    private func trash(_ ids: [String], selection: MixedDeletionPlan.Selection = .photos) {
        trashSelection = selection
        trashRequest = ids
    }
    private func newAlbum(_ ids: [String], photosCount: Int) {
        albumRequest = MacAlbumRequest(ids: ids, photosCount: newAlbumKind == .shotDex ? ids.count : photosCount, kind: newAlbumKind)
    }

    struct Album: Sendable, Equatable {
        let id: String
        let title: String
    }

    /// A selection larger than this is not read as the menu opens (it
    /// would hold the click): its rows are all shown and each action reads
    /// what it needs off the main actor. Quick Look and Share, which write
    /// files for every photo, stop here too.
    static let readLimit = 500

    init(dependencies: MacDependencies) {
        self.dependencies = dependencies
        // Last session's shared files go — once a launch, not per window.
        MacPhotosExport.clearOnce()
        // The share services' sample file, written before the first menu.
        Task.detached(priority: .utility) { _ = Self.shareSample }
    }

    /// `facts` as read for the menu, or read now (off the main actor) for
    /// a selection too large to read as it opened.
    private func resolved(_ facts: Facts, ids: [String]) async -> Facts {
        guard !facts.isKnown else { return facts }
        let database = dependencies.database
        return await Task.detached(priority: .userInitiated) { Facts.read(ids, database: database) }.value
    }

    func loadAlbums() async {
        #if DEBUG
        if MacDemoLibrary.isOn {
            canUseAlbums = true
            albums = ["Kyoto Autumn", "Iceland 2026", "Portfolio", "Dolomites", "Street 2025", "Night Walks"]
                .map { Album(id: "demo-album-\($0)", title: $0) }
            return
        }
        #endif
        canUseAlbums = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
        guard canUseAlbums else { albums = []; return }
        let read = await Task.detached(priority: .utility) {
            PhotoLibraryService.fetchUserAlbums().map { Album(id: $0.localIdentifier, title: $0.localizedTitle ?? "") }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }.value
        // A newer read (the library changed again) wins.
        guard !Task.isCancelled else { return }
        albums = read
    }

    // MARK: Building

    /// The menu for `ids` (the selection, or the one photo right-clicked).
    func menu(for ids: [String], includesHide: Bool = true) -> NSMenu? {
        guard !ids.isEmpty else { return nil }
        let isLarge = ids.count > Self.readLimit
        let facts = isLarge ? Facts() : Facts.read(ids, database: dependencies.database)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let allOffline = ids.allSatisfy(offline.contains)

        if !allOffline, !isLarge {
            menu.addItem(item(String(localized: "Quick Look", comment: "Mac photo menu"), id: "quickLook") { [weak self] in
                self?.showQuickLook(ids, facts: facts)
            })
        }
        menu.addItem(.separator())

        menu.addItem(item(String(localized: "Get Info", comment: "Mac photo menu"), id: "getInfo") {
            NotificationCenter.default.post(name: .macGetInfo, object: "show")
        })
        menu.addItem(.separator())

        let marks = dependencies.photoMarks
        let single = ids.count == 1 ? ids[0] : nil
        let rating = NSMenuItem(title: MarkCopy.rating, action: nil, keyEquivalent: "")
        rating.identifier = NSUserInterfaceItemIdentifier("rating")
        rating.submenu = NSMenu()
        for stars in StarRating.range.reversed() {
            let row = item(PhotoMarkMenuTitles.rating(stars), id: "rating.\(stars)") { [weak self] in
                Task { await marks.apply(.rate(stars), to: ids); self?.changed(ids) }
            }
            row.state = single.map { marks.rating(for: $0, photosRating: facts.photosRatings[$0]) == stars } == true ? .on : .off
            row.setAccessibilityLabel(stars == 0 ? MarkCopy.noRating : MarkCopy.starsAccessibility(stars))
            rating.submenu?.addItem(row)
        }
        menu.addItem(rating)

        let flag = NSMenuItem(title: MarkCopy.flag, action: nil, keyEquivalent: "")
        flag.identifier = NSUserInterfaceItemIdentifier("flag")
        flag.submenu = NSMenu()
        flag.submenu?.autoenablesItems = false
        for (title, value, key) in [(MarkCopy.pick, PhotoFlag?.some(.pick), "pick"), (MarkCopy.reject, PhotoFlag?.some(.reject), "reject")] {
            let row = item(title, id: "flag.\(key)") { [weak self] in
                Task { await marks.apply(.flag(value), to: ids); self?.changed(ids) }
            }
            row.state = single.map { marks.flag(for: $0) == value } == true ? .on : .off
            flag.submenu?.addItem(row)
        }
        let clear = item(MarkCopy.clearFlag, id: "flag.clear") { [weak self] in
            Task { await marks.apply(.flag(nil), to: ids); self?.changed(ids) }
        }
        clear.isEnabled = single.map { marks.flag(for: $0) != nil } ?? true
        flag.submenu?.addItem(clear)
        menu.addItem(flag)

        // Favorite is Photos' own mark: only for photos that are in Photos.
        if isLarge || !facts.photosAssetIds.isEmpty {
            let allFavorite = !isLarge && facts.photosIds.allSatisfy(facts.favoriteIds.contains)
            let title = allFavorite ? String(localized: "Unfavorite", comment: "Mac photo menu: remove from Favorites")
                                    : String(localized: "Favorite", comment: "Mac photo menu: add to Favorites")
            menu.addItem(item(title, id: "favorite") { [weak self] in
                self?.setFavorite(!allFavorite, ids: ids, facts: facts)
            })
        }
        menu.addItem(.separator())

        // ShotDex albums take any photo; Photos' need full access and a Photos copy.
        if namesAlbumKinds || (canUseAlbums && (isLarge || !facts.photosAssetIds.isEmpty)) {
            menu.addItem(albumItem(ids, facts: facts, isLarge: isLarge))
        }
        if !allOffline, !isLarge {
            menu.addItem(shareItem(ids, facts: facts))
        }
        menu.addItem(.separator())

        // Show in Finder: the files on a connected folder or drive.
        if !allOffline, isLarge || !facts.fileCopies.isEmpty {
            menu.addItem(item(String(localized: "Show in Finder", comment: "Mac photo menu"), id: "showInFinder") { [weak self] in
                guard let self else { return }
                Task { self.showInFinder(await self.resolved(facts, ids: ids)) }
            })
            menu.addItem(.separator())
        }

        // Keep on This Mac (board `MAC_KeepOnMac`): only photos on a drive or a
        // server have anything to keep; kept ones can have their copies removed.
        if !isLarge {
            let database = dependencies.database
            let keepable = (try? KeepSelectionQueries(database: database).read(ids).keepable) ?? []
            if !keepable.isEmpty {
                menu.addItem(item(MacKeepRequest.menuTitle, id: "keepOnMac") { [weak self] in
                    self?.keepRequest = MacKeepRequest(ids: ids)
                })
            }
            let keptIds = (try? dependencies.keepRunner.store.keptIds()) ?? []
            let kept = ids.filter(keptIds.contains)
            if !kept.isEmpty {
                menu.addItem(item(MacOnThisMacScreen.removeTitle, id: "removeFromMac") { [weak self] in
                    // Asked first: a copy of a photo on an unplugged drive cannot come back until it is plugged in.
                    let alert = NSAlert()
                    alert.messageText = String(AttributedString(localized: "Remove ^[\(kept.count) kept copy](inflect: true) from this Mac?",
                                                                comment: "On This Mac: confirm Remove from This Mac").characters)
                    alert.informativeText = String(localized: "The photos stay on their drive or server. You can’t open them here while it’s disconnected.",
                                                   comment: "On This Mac: what removing kept copies means")
                    alert.addButton(withTitle: MacOnThisMacScreen.removeTitle).hasDestructiveAction = true
                    alert.addButton(withTitle: String(localized: "Cancel", comment: "Mac Keep sheet: close without keeping"))
                    guard alert.runModal() == .alertFirstButtonReturn else { return }
                    self?.dependencies.keepRunner.remove(ids: kept)
                    MacDependencies.showToast(kept.count == 1
                        ? String(localized: "Removed 1 kept copy from this Mac", comment: "Mac toast after Remove from This Mac, one")
                        : String(localized: "Removed \(kept.count) kept copies from this Mac", comment: "Mac toast after Remove from This Mac"))
                })
            }
            menu.addItem(.separator())
        }

        if includesHide {
            menu.addItem(item(String(localized: "Hide…", comment: "Mac photo menu: hide the photos in ShotDex (asks how)"), id: "hide") { [weak self] in
                self?.requestHide(ids)
            })
        }
        // In an album: out of the album, the photo stays in the library.
        if let albumId = openShotDexAlbumId {
            menu.addItem(item(String(localized: "Remove from Album", comment: "Mac photo menu: take the photos out of the open album"), id: "removeFromAlbum") { [weak self] in
                self?.remove(ids, fromShotDexAlbum: albumId)
            })
        } else if let albumId = openAlbumId {
            menu.addItem(item(String(localized: "Remove from Album", comment: "Mac photo menu: take the photos out of the open album"), id: "removeFromAlbum") { [weak self] in
                guard let self else { return }
                Task { self.remove(await self.resolved(facts, ids: ids).photosAssetIds, fromAlbum: albumId) }
            })
        }
        menu.addItem(item(String(localized: "Move to Trash", comment: "Mac photo menu"), id: "trash") { [weak self] in
            self?.trash(ids)
        })
        // No separator first or last, none doubled.
        while menu.items.first?.isSeparatorItem == true { menu.removeItem(at: 0) }
        while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        for index in stride(from: menu.items.count - 1, to: 0, by: -1)
        where menu.items[index].isSeparatorItem && menu.items[index - 1].isSeparatorItem {
            menu.removeItem(at: index)
        }
        return menu
    }

    /// Add to Album (board `MAC_ContextMenu`, FS-19.05 §6, AC-61): New Album
    /// rows, then ShotDex's albums (any photo), then Photos' — dimmed while a
    /// chosen photo has no Photos copy, with the reason as the last line.
    private func albumItem(_ ids: [String], facts: Facts, isLarge: Bool) -> NSMenuItem {
        let album = NSMenuItem(title: String(localized: "Add to Album", comment: "Mac photo menu: submenu"), action: nil, keyEquivalent: "")
        album.identifier = NSUserInterfaceItemIdentifier("addToAlbum")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        // A Photos album needs full access; a ShotDex one never does.
        let canMakeAlbum = newAlbumKind == .shotDex || canUseAlbums
        let withSelection = item(String(localized: "New Album with Selection", comment: "Mac photo menu: Add to Album"), id: "album.newWithSelection") { [weak self] in
            self?.newAlbum(ids, photosCount: facts.isKnown ? facts.photosAssetIds.count : ids.count)
        }
        withSelection.isEnabled = canMakeAlbum
        submenu.addItem(withSelection)
        let empty = item(String(localized: "New Album…", comment: "Mac photo menu: Add to Album, an empty album"), id: "album.new") { [weak self] in
            self?.newAlbum([], photosCount: 0)
        }
        empty.isEnabled = canMakeAlbum
        submenu.addItem(empty)
        let shotDex = shotDexAlbums.filter { $0.id != openShotDexAlbumId }
        if !shotDex.isEmpty {
            submenu.addItem(.separator())
            submenu.addItem(.sectionHeader(title: String(localized: "ShotDex Albums", comment: "Add to Collection: albums ShotDex keeps, holding photos from any source")))
            for entry in shotDex {
                submenu.addItem(item(entry.name, id: "shotDexAlbum.\(entry.id)") { [weak self] in
                    self?.add(ids, toShotDexAlbum: entry.id)
                })
            }
        }
        let photosAlbums = canUseAlbums ? albums.filter { $0.id != openAlbumId } : []
        if !photosAlbums.isEmpty {
            submenu.addItem(.separator())
            submenu.addItem(.sectionHeader(title: namesAlbumKinds
                ? String(localized: "Photos Albums", comment: "Add to Collection: albums of the Photos app")
                : String(localized: "Albums", comment: "Mac photo menu: Add to Album, the list")))
            // Read with the menu, as the facts are: a large selection is not held up, and each row reads again.
            let outside = isLarge ? [] : ((try? ShotDexAlbumStore(database: dependencies.database).photosOnlyOutside(ids)) ?? [])
            for entry in photosAlbums {
                let row = item(entry.title, id: "album.\(entry.id)") { [weak self] in
                    self?.addToPhotosAlbum(ids, facts: facts, albumId: entry.id)
                }
                row.isEnabled = outside.isEmpty
                submenu.addItem(row)
            }
            if !outside.isEmpty { submenu.addItem(Self.noteItem(ShotDexAlbumStore.photosAlbumLimit)) }
        }
        album.submenu = submenu
        return album
    }

    /// The share services for photo files; the files themselves are found
    /// (and Photos originals written out) only once one is picked.
    private func shareItem(_ ids: [String], facts: Facts) -> NSMenuItem {
        let share = NSMenuItem(title: String(localized: "Share", comment: "Mac photo menu: submenu"), action: nil, keyEquivalent: "")
        share.identifier = NSUserInterfaceItemIdentifier("share")
        let submenu = NSMenu()
        for service in Self.shareServices {
            let row = item(service.menuItemTitle, id: "share.\(service.title)") { [weak self] in
                guard let self else { return }
                Task {
                    let urls = await self.files(for: ids, facts: facts)
                    guard !urls.isEmpty else {
                        self.failure = String(localized: "These photos couldn't be shared — their files are only in the cloud. Open one in the viewer to download it.", comment: "Mac photo menu: Share found no file")
                        return
                    }
                    service.perform(withItems: urls)
                }
            }
            row.image = service.image
            submenu.addItem(row)
        }
        share.submenu = submenu
        share.isEnabled = !submenu.items.isEmpty
        return share
    }

    /// A one-pixel JPEG: the services offered for a photo file are asked
    /// with a file that exists, before the real ones are written out.
    nonisolated private static let shareSample: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexShareSample.jpg")
        if !FileManager.default.fileExists(atPath: url.path),
           let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
           let image = context.makeImage(),
           let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
        }
        return url
    }()

    /// Asked once: loading the sharing extensions costs a click its speed.
    static let shareServices = NSSharingService.sharingServices(forItems: [shareSample])

    private func item(_ title: String, id: String, perform: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(MacMenuAction.run(_:)), keyEquivalent: "")
        let action = MacMenuAction(perform)
        item.target = action
        item.representedObject = action
        item.identifier = NSUserInterfaceItemIdentifier("photoMenu.\(id)")
        item.setAccessibilityIdentifier("photoMenu.\(id)")
        return item
    }

    // MARK: Acting

    private func setFavorite(_ isFavorite: Bool, ids: [String], facts: Facts) {
        serially { await self.writeFavorite(isFavorite, ids: ids, facts: facts) }
    }

    private func writeFavorite(_ isFavorite: Bool, ids: [String], facts: Facts) async {
        let photoLibrary = dependencies.photoLibrary, metadataStore = dependencies.metadataStore
        let facts = await resolved(facts, ids: ids)
        var done = Array(facts.photosIds)
        #if DEBUG
        // The demo has no assets: its favorites are only rows.
        if MacDemoLibrary.isOn { done = ids }
        #endif
        let assetIds = facts.photosAssetIds, written = done
        guard !written.isEmpty else {
            failure = String(localized: "None of these photos are in Photos, so they can't be favorites.", comment: "Mac photo menu: Favorite on photos not in Photos")
            return
        }
        if !assetIds.isEmpty {
            let assets = await Task.detached(priority: .userInitiated) { PhotoLibraryService.fetchAssets(ids: assetIds) }.value
            if !assets.isEmpty {
                do {
                    try await photoLibrary.setFavorite(isFavorite, for: assets)
                } catch {
                    failure = error.localizedDescription
                    return
                }
            }
        }
        await Task.detached(priority: .userInitiated) {
            try? metadataStore.updateFavorites(assetIds: written, isFavorite: isFavorite)
        }.value
        // Favorite is Photos' own: say what stayed as it was.
        let skipped = ids.count - written.count
        if skipped > 0 {
            failure = String(localized: "\(skipped) of these photos aren't in Photos, so they stay as they were.",
                             comment: "Mac: favorite on a mix of Photos and folder photos (plural)")
        }
        changed(ids)
    }

    /// Marks land in the order they were asked for: "3" then "5" quickly
    /// ends on 5 stars, whichever Photos read or write is slower.
    @ObservationIgnored private var markChain: Task<Void, Never>?

    private func serially(_ work: @escaping @MainActor () async -> Void) {
        let previous = markChain
        markChain = Task {
            await previous?.value
            await work()
        }
    }

    func remove(_ assetIds: [String], fromAlbum albumId: String) {
        let photoLibrary = dependencies.photoLibrary
        Task {
            #if DEBUG
            // The demo's albums are slices of rows: Photos is never asked.
            if MacDemoLibrary.isOn {
                failure = String(localized: "The demo library's albums can't be changed.", comment: "Mac Albums: demo")
                return
            }
            #endif
            let found = await Task.detached(priority: .userInitiated) {
                (MacAssetMap(PhotoLibraryService.fetchAssets(ids: assetIds)),
                 MacCollectionBox(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject))
            }.value
            guard let collection = found.1.collection, !found.0.byId.isEmpty else { return }
            do {
                try await photoLibrary.removeAssets(Array(found.0.byId.values), from: collection)
                NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    func add(_ assetIds: [String], toAlbum albumId: String) {
        let photoLibrary = dependencies.photoLibrary
        Task {
            let (assets, collection) = await Task.detached(priority: .userInitiated) {
                (PhotoLibraryService.fetchAssets(ids: assetIds),
                 PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject)
            }.value
            // The demo's albums are names only, and its photos have no assets.
            guard let collection, !assets.isEmpty else {
                #if DEBUG
                if MacDemoLibrary.isOn {
                    failure = String(localized: "The demo library's albums can't be changed.", comment: "Mac Albums: demo")
                    return
                }
                #endif
                failure = collection == nil
                    ? String(localized: "The album is no longer in Photos.", comment: "Mac photo menu: Add to Album, album gone")
                    : String(localized: "None of these photos are in Photos, so they can't go into a Photos album.", comment: "Mac photo menu: Add to Album, no Photos assets")
                return
            }
            do { try await photoLibrary.addAssets(assets, to: collection) } catch { failure = error.localizedDescription }
        }
    }

    /// Photos dragged onto an album in the sidebar (FS-18.01b §5, AC-26):
    /// the ones not yet in it are added, and Edit › Undo Add to Album takes
    /// exactly those out again. Photos that live only in a folder or on a
    /// server cannot go into a Photos album: they are skipped, and a toast
    /// says how many were skipped or already in the album. Undo is on the
    /// Edit menu before Photos has written the add, so a quick ⌘Z lands —
    /// its write waits for the add (`albumWrites`).
    func dropOnAlbum(_ ids: [String], albumId: String, undoManager: UndoManager?) {
        guard !ids.isEmpty else { return }
        let database = dependencies.database
        #if DEBUG
        if MacDemoLibrary.isOn {
            // The demo's albums change in memory only, never in Photos.
            let plan = AlbumDropPlan.plan(dragged: ids, albumMembers: Set(MacDemoLibrary.albumPhotoIds(albumId) ?? []),
                                          addable: MacAlbumDropFacts.inPhotos(ids, database: database))
            if !plan.isEmpty {
                Self.registerAlbumUndo(undoManager, token: MacAlbumUndoToken(), added: true, ids: plan.undoRemoves, albumId: albumId, photoLibrary: nil)
                MacDemoLibrary.addToAlbum(plan.toAdd, albumId: albumId)
                NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
            }
            if let line = plan.outcomeLine { MacDependencies.showToast(line) }
            return
        }
        #endif
        let photoLibrary = dependencies.photoLibrary
        Task {
            let facts = await Task.detached(priority: .userInitiated) { Facts.read(ids, database: database) }.value
            guard facts.isKnown else {
                failure = String(localized: "ShotDex couldn’t read these photos. Try again.", comment: "Mac: photos dropped on a sidebar album could not be read from the index")
                return
            }
            let found = await Task.detached(priority: .userInitiated) { () -> (Set<String>, MacCollectionBox) in
                guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject else {
                    return ([], MacCollectionBox(nil))
                }
                var members = Set<String>()
                PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in members.insert(asset.localIdentifier) }
                return (members, MacCollectionBox(collection))
            }.value
            guard let collection = found.1.collection else {
                failure = String(localized: "The album is no longer in Photos.", comment: "Mac photo menu: Add to Album, album gone")
                return
            }
            // By photo: one in the album when every Photos item it has is (a merged photo may have two).
            let members = found.0
            let byPhoto = facts.photosAssetIdsByPhoto
            let memberPhotos = Set(byPhoto.compactMap { photo, assets in assets.allSatisfy(members.contains) ? photo : nil })
            let plan = AlbumDropPlan.plan(dragged: ids, albumMembers: memberPhotos, addable: Set(byPhoto.keys))
            guard !plan.isEmpty else {
                if let line = plan.outcomeLine { MacDependencies.showToast(line) }
                return
            }
            let toAdd = plan.toAdd.flatMap { byPhoto[$0] ?? [] }.filter { !members.contains($0) }
            // On the Edit menu before the write: a quick ⌘Z waits for the add on the chain.
            let token = MacAlbumUndoToken()
            Self.registerAlbumUndo(undoManager, token: token, added: true, ids: toAdd, albumId: albumId, photoLibrary: photoLibrary)
            Self.albumWrite {
                let assets = await Task.detached(priority: .userInitiated) { MacAssetMap(PhotoLibraryService.fetchAssets(ids: toAdd)) }.value
                do {
                    try await photoLibrary.addAssets(Array(assets.byId.values), to: collection)
                    // Said once it is true.
                    if let line = plan.outcomeLine { MacDependencies.showToast(line) }
                } catch {
                    // Nothing went in: no Undo for it, and no Redo that would add it after all.
                    undoManager?.removeAllActions(withTarget: token)
                    token.release()
                    self.failure = String(localized: "The photos couldn’t be added to the album. \(error.localizedDescription)",
                                          comment: "Mac: photos dropped on a Photos album could not be added; the argument is the reason")
                }
                NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
            }
        }
    }

    /// The last album write (a drop's add, an Undo or a Redo); the next waits for it.
    private static var albumUndoChain: Task<Void, Never>?

    /// Runs `work` after every album write before it: a quick Undo then
    /// Redo — or an Undo right after the drop — lands in that order.
    private static func albumWrite(_ work: @escaping @MainActor () async -> Void) {
        let previous = albumUndoChain
        albumUndoChain = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    /// Edit › Undo Add to Album / Redo Add to Album: the opposite write on
    /// the same photos, and its own redo. A write that fails says so.
    static func registerAlbumUndo(_ undoManager: UndoManager?, token: MacAlbumUndoToken, added: Bool, ids: [String], albumId: String,
                                  photoLibrary: PhotoLibraryService?) {
        guard let undoManager, !ids.isEmpty else { return }
        token.retain()
        undoManager.registerUndo(withTarget: token) { token in
            // AppKit runs Edit › Undo / Redo (`undo:` down the responder chain) on the main thread.
            MainActor.assumeIsolated {
                albumWrite {
                    do {
                        try await Self.setMembership(!added, ids: ids, albumId: albumId, photoLibrary: photoLibrary)
                    } catch {
                        MacDependencies.showToast(added
                            ? String(localized: "Couldn’t undo Add to Album. \(error.localizedDescription)",
                                     comment: "Mac toast: Edit › Undo Add to Album failed; the argument is the reason")
                            : String(localized: "Couldn’t redo Add to Album. \(error.localizedDescription)",
                                     comment: "Mac toast: Edit › Redo Add to Album failed; the argument is the reason"))
                    }
                    NotificationCenter.default.post(name: .macAlbumChanged, object: albumId)
                }
                registerAlbumUndo(undoManager, token: token, added: !added, ids: ids, albumId: albumId, photoLibrary: photoLibrary)
            }
        }
        undoManager.setActionName(String(localized: "Add to Album", comment: "Mac: Edit › Undo Add to Album (photos dragged onto a sidebar album)"))
    }

    /// Puts `ids` (Photos item ids) into the album, or takes them out.
    private static func setMembership(_ inAlbum: Bool, ids: [String], albumId: String, photoLibrary: PhotoLibraryService?) async throws {
        #if DEBUG
        if MacDemoLibrary.isOn {
            if inAlbum { MacDemoLibrary.addToAlbum(ids, albumId: albumId) } else { MacDemoLibrary.removeFromAlbum(ids, albumId: albumId) }
            return
        }
        #endif
        guard let photoLibrary else { return }
        let found = await Task.detached(priority: .userInitiated) {
            (MacAssetMap(PhotoLibraryService.fetchAssets(ids: ids)),
             MacCollectionBox(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject))
        }.value
        guard let collection = found.1.collection else { throw MacAlbumWriteError.albumGone }
        // Photos deleted since: nothing left to move.
        guard !found.0.byId.isEmpty else { return }
        let assets = Array(found.0.byId.values)
        if inAlbum {
            try await photoLibrary.addAssets(assets, to: collection)
        } else {
            try await photoLibrary.removeAssets(assets, from: collection)
        }
    }

    /// A new album named `name` holding `ids`: a ShotDex album once the
    /// library has a source besides Photos (it takes every photo), else a
    /// Photos album with their Photos assets (none: empty).
    func createAlbum(named name: String, ids: [String], kind: ShotDexAlbumStore.NewAlbumKind = .photos) {
        if kind == .shotDex {
            createShotDexAlbum(named: name, ids: ids)
            return
        }
        let photoLibrary = dependencies.photoLibrary, database = dependencies.database
        Task {
            #if DEBUG
            // Never a real album from the demo.
            if MacDemoLibrary.isOn {
                albums.append(Album(id: "demo-album-\(name)", title: name))
                return
            }
            #endif
            let assets = await Task.detached(priority: .userInitiated) {
                PhotoLibraryService.fetchAssets(ids: Facts.read(ids, database: database).photosAssetIds)
            }.value
            // A selection with nothing in Photos makes no empty album by surprise.
            guard ids.isEmpty || !assets.isEmpty else {
                failure = String(localized: "None of these photos are in Photos, so they can't go into a Photos album.", comment: "Mac photo menu: Add to Album, no Photos assets")
                return
            }
            do {
                let collection = try await photoLibrary.createAlbum(named: name)
                try await photoLibrary.addAssets(assets, to: collection)
            } catch {
                failure = error.localizedDescription
            }
            await loadAlbums()
        }
    }

    private func showInFinder(_ facts: Facts) {
        let roots = dependencies.folderRoots, copies = facts.fileCopies
        Task {
            let urls = await Task.detached(priority: .userInitiated) { Self.existingFiles(copies, roots: roots).map(\.url) }.value
            guard !urls.isEmpty else { NSSound.beep(); return }
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    private func showQuickLook(_ ids: [String], facts: Facts) {
        let panel = quickLook ?? MacQuickLook()
        quickLook = panel
        quickLookTask?.cancel()
        // The first 50 (as Finder previews a large selection page by page):
        // each Photos one may be a download.
        let ids = Array(ids.prefix(50))
        quickLookTask = Task {
            let urls = await files(for: ids, facts: facts)
            guard !Task.isCancelled else { return }
            guard !urls.isEmpty else {
                failure = String(localized: "These photos couldn't be opened — their files are only in the cloud. Open one in the viewer to download it.", comment: "Mac photo menu: Quick Look found no file")
                return
            }
            panel.show(urls)
            // Albums' Recently Viewed: what Quick Look showed from Photos.
            for id in facts.photosAssetIds.prefix(50).reversed() { dependencies.recentActivity.recordViewed(id) }
        }
    }

    /// The copies whose file is there now (a drive may have gone); `local`:
    /// on this Mac too, not only in the cloud — Quick Look and Share would
    /// otherwise download it with no bar.
    nonisolated private static func existingFiles(_ copies: [Facts.FileCopy], roots: FolderSourceRoots,
                                                  local: Bool = false) -> [(photoId: String, url: URL)] {
        copies.compactMap { copy in
            roots.fileURL(sourceId: copy.sourceId, relativePath: copy.relativePath)
                .flatMap { FileManager.default.fileExists(atPath: $0.path) && !(local && MacPhotoFiles.isDataless($0)) ? (copy.photoId, $0) : nil }
        }
    }

    /// A file for each photo: the copy on a connected folder or drive, else
    /// the Photos version (the edit, if it has one — as a drag out gives,
    /// FS-18.01b §5) written to a temporary file. Off the main actor.
    func files(for ids: [String], facts: Facts) async -> [URL] {
        let roots = dependencies.folderRoots, copies = facts.fileCopies
        let found = await Task.detached(priority: .userInitiated) { Self.existingFiles(copies, roots: roots, local: true) }.value
        var urls = found.map(\.url)
        // A photo whose file is not there falls back to its Photos copy.
        let covered = Set(found.map(\.photoId))
        let fromPhotos = facts.photosAssetIdsByPhoto.filter { !covered.contains($0.key) }.compactMap(\.value.first)
        if !fromPhotos.isEmpty { urls += await MacPhotosExport.write(assetIds: fromPhotos) }
        #if DEBUG
        // The demo's pictures, as files, so Quick Look and Share have one.
        if MacDemoLibrary.isOn, urls.isEmpty {
            urls = await Task.detached(priority: .userInitiated) { MacDemoLibrary.pictureFiles(for: ids) }.value
        }
        #endif
        return urls
    }

    // MARK: Facts

    /// Where the photos live: one indexed read of their copies and favorite
    /// flag. A selection of thousands is read in one statement per 900 ids.
    struct Facts: Sendable {
        struct FileCopy: Sendable {
            let photoId: String
            let sourceId: String
            let relativePath: String
        }

        /// False for a selection too large to read as the menu opened.
        var isKnown = false
        var fileCopies: [FileCopy] = []
        /// Photo id → its PHAsset ids (a merged photo may hold two).
        var photosAssetIdsByPhoto: [String: [String]] = [:]
        var favoriteIds: Set<String> = []
        /// Stars as the index last read them from Photos (FS-01.12).
        var photosRatings: [String: Int] = [:]

        var photosIds: Set<String> { Set(photosAssetIdsByPhoto.keys) }
        var photosAssetIds: [String] { photosAssetIdsByPhoto.values.flatMap { $0 } }

        nonisolated static func read(_ ids: [String], database: AppDatabase) -> Facts {
            var facts = Facts()
            // A failed read stays unknown: the rows show and each action reads again.
            do {
            try database.reader.read { db in
                for chunk in stride(from: 0, to: ids.count, by: 900).map({ Array(ids[$0..<min(ids.count, $0 + 900)]) }) {
                    let marks = databaseQuestionMarks(count: chunk.count)
                    let args = StatementArguments(chunk)
                    let copies = try Row.fetchCursor(db, sql: """
                        SELECT c.photoId, c.kind, c.sourceId, c.relativePath, c.photoKitId
                        FROM photo_copies c
                        WHERE c.photoId IN (\(marks)) AND c.isHidden = 0 AND c.missingSince IS NULL
                        """, arguments: args)
                    while let row = try copies.next() {
                        let photoId: String = row[0]
                        switch row[1] as String? {
                        case "photos":
                            if let assetId: String = row[4] { facts.photosAssetIdsByPhoto[photoId, default: []].append(assetId) }
                        case "file":
                            if let sourceId: String = row[2], let path: String = row[3] {
                                facts.fileCopies.append(FileCopy(photoId: photoId, sourceId: sourceId, relativePath: path))
                            }
                        default: break
                        }
                    }
                    let rows = try Row.fetchCursor(db, sql: "SELECT assetId, isFavorite, rating FROM photo_metadata WHERE assetId IN (\(marks))",
                                                   arguments: args)
                    while let row = try rows.next() {
                        let id: String = row[0]
                        if row[1] as Bool? == true { facts.favoriteIds.insert(id) }
                        if let rating: Int = row[2] { facts.photosRatings[id] = rating }
                    }
                }
            }
            } catch {
                return Facts()
            }
            facts.isKnown = true
            return facts
        }
    }
}

/// A name asked for a new album; `ids` empty for New Album….
struct MacAlbumRequest: Identifiable {
    let id = UUID()
    let ids: [String]
    /// How many of them the album gets: those in Photos for a Photos album, all for a ShotDex one.
    let photosCount: Int
    /// Which kind New Album makes (FS-19.05 §6).
    var kind: ShotDexAlbumStore.NewAlbumKind = .photos
}

/// `None`, `★` … `★★★★★`, as the iOS rating menu.
enum PhotoMarkMenuTitles {
    static func rating(_ stars: Int) -> String {
        stars == 0 ? MarkCopy.noRating : String(repeating: "★", count: stars)
    }
}

/// A menu row's closure, kept alive by the row.
final class MacMenuAction: NSObject {
    private let perform: @MainActor () -> Void

    init(_ perform: @escaping @MainActor () -> Void) {
        self.perform = perform
    }

    @MainActor @objc func run(_ sender: Any?) { perform() }
}

/// Quick Look on photo files: the shared panel, fed from here.
@MainActor
final class MacQuickLook: NSObject, QLPreviewPanelDataSource {
    private var urls: [URL] = []
    private var keys: Any?

    func show(_ urls: [URL]) {
        self.urls = urls
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
        // No view of ours owns the panel (no responder takes its control),
        // so Escape and Space, which close it in Finder, are caught here.
        if keys == nil {
            // Local monitors fire on the main thread.
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let keyCode = event.keyCode
                // The event stays out here: only whether it was taken crosses over.
                let isTaken = MainActor.assumeIsolated { () -> Bool in
                    guard let self else { return false }
                    // Closed some other way (its button, ⌘W): the monitor goes.
                    guard panel.isVisible else { self.stopKeys(); return false }
                    // Only keys meant for the panel: a space typed in search stays.
                    guard panel.isKeyWindow, [53, 49].contains(keyCode) else { return false }
                    panel.orderOut(nil)
                    self.stopKeys()
                    return true
                }
                return isTaken ? nil : event
            }
        }
    }

    private func stopKeys() {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
    }

    // QLPreviewPanel asks its data source on the main thread.
    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { index < urls.count ? urls[index] as NSURL : nil }
    }
}

/// Photos' versions written to temporary files, for Quick Look and Share:
/// each in a folder of its own (two photos may share a name), all removed
/// at the next launch.
enum MacPhotosExport {
    nonisolated static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ShotDexShare", isDirectory: true)
    }

    /// Last launch's files, removed off the main actor — once, however many
    /// windows open (a second window must not take the first one's files).
    @MainActor static func clearOnce() {
        guard !hasCleared else { return }
        hasCleared = true
        let folder = folder
        Task.detached(priority: .background) { try? FileManager.default.removeItem(at: folder) }
    }

    @MainActor private static var hasCleared = false

    static func write(assetIds: [String]) async -> [URL] {
        let assets = await Task.detached(priority: .userInitiated) { PhotoLibraryService.fetchAssets(ids: assetIds) }.value
        var urls: [URL] = []
        for asset in assets {
            let resources = PHAssetResource.assetResources(for: asset)
            // The edit when there is one, else the original.
            guard let resource = resources.first(where: { $0.type == .fullSizePhoto || $0.type == .fullSizeVideo })
                ?? resources.first(where: { $0.type == .photo || $0.type == .video }) else { continue }
            let own = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            let url = own.appendingPathComponent(resource.originalFilename)
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            do {
                try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
                urls.append(url)
            } catch {
                continue
            }
        }
        return urls
    }
}

extension Notification.Name {
    /// An album's photos changed from the app (Remove from Album): the open
    /// album reads its photos again.
    static let macAlbumChanged = Notification.Name("macAlbumChanged")
}

/// Why an album Undo or Redo wrote nothing.
enum MacAlbumWriteError: LocalizedError {
    case albumGone

    var errorDescription: String? {
        String(localized: "The album is no longer in Photos.", comment: "Mac photo menu: Add to Album, album gone")
    }
}

/// The target of one drop's Undo and Redo, so a drop whose add failed can
/// take its own entries off the Edit menu and nobody else's. The undo
/// manager does not retain targets: `live` does, for the life of the app (a
/// few bytes a drop).
@MainActor
final class MacAlbumUndoToken {
    private static var live: [ObjectIdentifier: MacAlbumUndoToken] = [:]

    func retain() { Self.live[ObjectIdentifier(self)] = self }
    func release() { Self.live[ObjectIdentifier(self)] = nil }
}
