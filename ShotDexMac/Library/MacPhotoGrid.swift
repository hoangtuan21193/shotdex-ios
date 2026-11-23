import AppKit
import Photos
import SwiftUI

/// The Library grid on the Mac (board `Main`, FS-18 K3): an
/// `NSCollectionView` of square tiles in day sections, newest day first,
/// seven columns at 1440 wide. The rows come from the shared `LibraryModel`.
struct MacPhotoGrid: NSViewRepresentable {
    let items: [LibraryGridItem]
    let photoLibrary: PhotoLibraryService
    let asset: (String) -> PHAsset?
    /// A picture by asset id, for a library that is not Photos (the demo).
    var picture: ((String) -> CGImage?)? = nil
    /// The quarter turns of recipe edits (Image › Rotate, AC-20); a new
    /// generation redraws the tiles on screen.
    var rotations: MacRotations? = nil
    var rotationGeneration = 0
    /// Photos dragged out to Finder or another app (AC-27); nil keeps drags inside the app.
    var finderDrag: MacFinderDrag? = nil
    /// The rows are already newest first (a smart album); the Library
    /// model keeps the newest at the end.
    var isNewestFirst = false
    /// Day sections with headers (the Library, board `Main`); off, one flat
    /// run of tiles (a smart album, board `MAC_SmartAlbum`, as on iOS).
    var showsDays = true
    /// On This Day (board `MAC_OnThisDay`): each day section is a year,
    /// headed "2021  5 years ago · Hanoi, Vietnam".
    var yearHeaders: MacYearHeaders? = nil
    /// A new key opens the grid at its end (On This Day's newest year, on a
    /// new day); a delete or an index refresh keeps the scroll where it is.
    var endKey: String? = nil
    /// Tiles a row: 7 in the Library, 8 in an album (board `MAC_AlbumDetail`).
    var columns = MacGridMetrics.columns
    /// Photos with a copy on a server (FS-19.07 §8): the drive glyph.
    var onServer: Set<String> = []
    /// Photos whose every copy is on a drive or server not connected
    /// (FS-19.01b §2): the offline glyph, top right.
    var offline: Set<String> = []
    /// The selected asset ids, each time the selection changes.
    var onSelection: ((Set<String>) -> Void)? = nil
    /// Selected when the grid appears (the list's selection, after ⌘1).
    var initialSelection: Set<String> = []
    /// The right-click menu for these photos (board `MAC_ContextMenu`).
    var contextMenu: (([String]) -> NSMenu?)? = nil
    /// Favorite, stars and flag keys on the selection (`MacPhotoMenu.markKey`).
    var markKey: ((NSEvent) -> Bool)? = nil
    /// Bumped when the grid should take the keyboard back (the viewer closed).
    var focusGeneration = 0
    /// A double-click on a photo: the viewer (board `MAC_Viewer`).
    var onOpen: (() -> Void)? = nil
    /// Favorite, stars and flag per photo, drawn bottom-left on the tile
    /// (board `MAC_LibrarySelected`); a new generation redraws the tiles on screen.
    var marks: [String: LibraryTableQueries.Details] = [:]
    var marksGeneration = 0
    /// The model's id-list generation (`LibraryModel.contentGeneration`):
    /// when given, an unchanged number skips the update without comparing
    /// 55k ids on every SwiftUI pass.
    var generation: Int? = nil
    /// A PHAsset by newest-first position, from the model's non-blocking
    /// cache: a miss returns nil and resolves off the main actor. Without it
    /// `asset` is called, which fetches synchronously.
    var assetAt: ((Int) -> PHAsset?)? = nil
    /// Bumped when the cache resolved a chunk: tiles still without a
    /// picture ask again.
    var assetGeneration = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Whatever it is offered, never the collection's fitting size.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = MacGridMetrics.spacing
        layout.minimumLineSpacing = MacGridMetrics.spacing
        layout.sectionInset = NSEdgeInsets(top: 0, left: MacGridMetrics.sideInset, bottom: MacGridMetrics.sectionGap,
                                           right: MacGridMetrics.sideInset)
        layout.headerReferenceSize = NSSize(width: 0, height: MacGridMetrics.headerHeight)
        let collection = MacGridCollectionView()
        collection.collectionViewLayout = layout
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.backgroundColors = [.clear]
        collection.register(MacPhotoTile.self, forItemWithIdentifier: MacPhotoTile.identifier)
        collection.register(MacDayHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                            withIdentifier: MacDayHeader.identifier)
        collection.dataSource = context.coordinator
        collection.delegate = context.coordinator
        context.coordinator.collection = collection
        context.coordinator.adopt(initialSelection)
        collection.contextMenu = { [weak coordinator = context.coordinator] event in coordinator?.menu(for: event) }
        // Photos drag out as their ids, onto an album in the sidebar (AC-26),
        // and as file promises to Finder and other apps (AC-27).
        collection.setDraggingSourceOperationMask(.copy, forLocal: true)
        collection.setDraggingSourceOperationMask(finderDrag == nil ? [] : .copy, forLocal: false)
        let scroll = NSScrollView()
        scroll.documentView = collection
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.photoLibrary = photoLibrary
        coordinator.asset = asset
        coordinator.picture = picture
        coordinator.finderDrag = finderDrag
        coordinator.rotations = rotations
        coordinator.onSelection = onSelection
        coordinator.contextMenu = contextMenu
        (scroll.documentView as? MacGridCollectionView)?.markKey = markKey
        (scroll.documentView as? MacGridCollectionView)?.onOpen = onOpen
        if context.coordinator.focusGeneration != focusGeneration {
            context.coordinator.focusGeneration = focusGeneration
            // Back from the viewer: the photo it ended on is selected and in view.
            context.coordinator.reveal(initialSelection)
            if let view = scroll.documentView { DispatchQueue.main.async { view.window?.makeFirstResponder(view) } }
        }
        coordinator.marks(marks, generation: marksGeneration)
        coordinator.isOldestFirst = yearHeaders != nil
        if coordinator.columns != columns {
            coordinator.columns = columns
            // New tile sizes: every tile asks again at its new side.
            (scroll.documentView as? NSCollectionView)?.reloadData()
        }
        if coordinator.endKey != endKey {
            coordinator.endKey = endKey
            coordinator.scrollsToEnd = endKey != nil
        }
        if coordinator.yearHeaders != yearHeaders {
            coordinator.yearHeaders = yearHeaders
            (scroll.documentView as? NSCollectionView)?.reloadData()
        }
        let glyphsChanged = coordinator.onServer != onServer || coordinator.offline != offline
        coordinator.onServer = onServer
        coordinator.offline = offline
        coordinator.assetAt = assetAt
        coordinator.update(items, isNewestFirst: isNewestFirst, showsDays: showsDays, generation: generation,
                           forceReload: glyphsChanged)
        coordinator.assetsResolved(assetGeneration)
        coordinator.rotationsChanged(rotationGeneration)
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
        var finderDrag: MacFinderDrag?
        var rotations: MacRotations?
        private var lastRotationGeneration = 0

        /// A photo turned (or turned back): the tiles on screen draw again.
        func rotationsChanged(_ generation: Int) {
            guard generation != lastRotationGeneration, let collection else { return }
            lastRotationGeneration = generation
            let visible = collection.indexPathsForVisibleItems()
            if !visible.isEmpty { collection.reloadItems(at: visible) }
        }

        var focusGeneration = 0
        weak var collection: NSCollectionView?
        var photoLibrary: PhotoLibraryService?
        var asset: (String) -> PHAsset? = { _ in nil }
        var assetAt: ((Int) -> PHAsset?)?
        private var lastGeneration: Int?
        private var lastAssetGeneration = 0
        /// The newest-first rows and day sections being built off the main
        /// actor; a newer update cancels it.
        private var buildTask: Task<Void, Never>?
        var picture: ((String) -> CGImage?)?
        var onServer: Set<String> = []
        var offline: Set<String> = []
        var onSelection: ((Set<String>) -> Void)?
        /// Settings › General › Thumbnails (AC-67, AC-68); a change redraws the tiles on screen.
        private var fields = ThumbnailInfoFields.load()
        private var rows: [LibraryGridItem] = []
        private var sections: [PhotoGridSection] = []
        /// Videos per section, for the day header's words.
        private var sectionVideos: [Int] = []

        private var showsDays = true
        var yearHeaders: MacYearHeaders?

        override init() {
            super.init()
            // Selector-based: the center drops it when the coordinator goes.
            NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged),
                                                   name: UserDefaults.didChangeNotification, object: nil)
        }

        /// Any default changing posts this, on whatever thread wrote it.
        @objc nonisolated private func defaultsChanged() {
            Task { @MainActor [weak self] in self?.reloadFieldsIfChanged() }
        }

        private(set) var marks: [String: LibraryTableQueries.Details] = [:]
        private var marksGeneration = -1

        func marks(_ marks: [String: LibraryTableQueries.Details], generation: Int) {
            guard generation != marksGeneration else { return }
            marksGeneration = generation
            self.marks = marks
            redrawInfo()
        }

        private func reloadFieldsIfChanged() {
            let loaded = ThumbnailInfoFields.load()
            guard loaded != fields else { return }
            fields = loaded
            redrawInfo()
        }

        private func redrawInfo() {
            guard let collection else { return }
            // Text only: the pictures stay, nothing is fetched again.
            let side = MacGridMetrics.tileSide(contentWidth: collection.bounds.width, columns: columns)
            for case let tile as MacPhotoTile in collection.visibleItems() {
                guard let indexPath = collection.indexPath(for: tile) else { continue }
                let row = rows[sections[indexPath.section].range.lowerBound + indexPath.item]
                tile.showInfo(row, side: side, fields: fields, isOnServer: onServer.contains(row.assetId), isOffline: offline.contains(row.assetId), marks: marks[row.assetId])
            }
        }

        /// Sections run oldest first (On This Day: 2021 above 2025).
        var isOldestFirst = false
        var endKey: String?
        var columns = MacGridMetrics.columns
        /// Set by a new `endKey`, spent by the first build after it.
        var scrollsToEnd = false

        func update(_ items: [LibraryGridItem], isNewestFirst: Bool, showsDays: Bool, generation: Int?, forceReload: Bool) {
            if let generation {
                guard forceReload || showsDays != self.showsDays || generation != lastGeneration else { return }
                lastGeneration = generation
            } else {
                let newestFirst = isNewestFirst ? items : Array(items.reversed())
                guard forceReload || showsDays != self.showsDays || newestFirst.map(\.assetId) != rows.map(\.assetId) else { return }
            }
            self.showsDays = showsDays
            // The model keeps the newest at the end (the iOS grid anchors at
            // the bottom); the Mac reads top-down, newest day first. The
            // reverse and the day sections (51 ms at 55k) are built off the
            // main actor; the click that changed the list never waits on them.
            buildTask?.cancel()
            let selected = selectedSet
            let isOldestFirst = self.isOldestFirst
            buildTask = Task { [weak self] in
                let built = await Task.detached(priority: .userInitiated) {
                    let rows = isNewestFirst != isOldestFirst ? items : Array(items.reversed())
                    let sections = showsDays
                        ? PhotoGridSectionBuilder.sections(creationDates: rows.map(\.creationDateValue), granularity: .day)
                        : rows.isEmpty ? [] : [PhotoGridSection(kind: .undated, range: 0..<rows.count)]
                    let videos = sections.map { section in
                        rows[section.range].reduce(0) { $0 + (MediaKind(storedValue: $1.mediaType) == .video ? 1 : 0) }
                    }
                    // The photos selected before stay selected where they
                    // are now; the ones gone (deleted) leave the selection.
                    var kept = Set<IndexPath>(), keptIds = Set<String>()
                    if !selected.isEmpty {
                        for (index, section) in sections.enumerated() {
                            for position in section.range where selected.contains(rows[position].assetId) {
                                kept.insert(IndexPath(item: position - section.range.lowerBound, section: index))
                                keptIds.insert(rows[position].assetId)
                            }
                        }
                    }
                    return (rows, sections, videos, kept, keptIds)
                }.value
                guard let self, !Task.isCancelled else { return }
                // A click while the rows were built wins over the snapshot.
                let now = self.selectedSet
                (self.rows, self.sections, self.sectionVideos) = (built.0, built.1, built.2)
                self.collection?.reloadData()
                // Oldest on top opens at the newest year, at the bottom (FS-06.07 §4).
                if self.scrollsToEnd, !built.0.isEmpty, let collection = self.collection, let last = built.1.indices.last {
                    self.scrollsToEnd = false
                    collection.layoutSubtreeIfNeeded()
                    collection.scrollToItems(at: [IndexPath(item: built.1[last].range.count - 1, section: last)], scrollPosition: .bottom)
                }
                if let collection = self.collection, !selected.isEmpty || !now.isEmpty {
                    if now == selected {
                        collection.selectionIndexPaths = built.3
                        self.selectedSet = built.4
                    } else {
                        let paths = self.indexPaths(of: now)
                        collection.selectionIndexPaths = paths
                        self.selectedSet = Set(self.ids(at: paths))
                    }
                    self.reportSelection()
                }
            }
        }

        /// A chunk of assets resolved: tiles on screen that are still blank
        /// take their asset now.
        func assetsResolved(_ generation: Int) {
            guard generation != lastAssetGeneration, let collection else { return }
            lastAssetGeneration = generation
            let side = MacGridMetrics.tileSide(contentWidth: collection.bounds.width, columns: columns)
            for case let tile as MacPhotoTile in collection.visibleItems() where !tile.hasPicture {
                guard let indexPath = collection.indexPath(for: tile) else { continue }
                let index = sections[indexPath.section].range.lowerBound + indexPath.item
                guard index < rows.count, let asset = assetAt?(index) else { continue }
                let row = rows[index]
                tile.show(row, asset: asset, picture: nil, photoLibrary: photoLibrary, side: side,
                          turns: rotations?.turns(of: row.assetId) ?? 0, fields: fields, isOnServer: onServer.contains(row.assetId), isOffline: offline.contains(row.assetId), marks: marks[row.assetId])
            }
        }

        func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
            sections[section].range.count
        }

        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let tile = collectionView.makeItem(withIdentifier: MacPhotoTile.identifier, for: indexPath) as! MacPhotoTile
            let index = sections[indexPath.section].range.lowerBound + indexPath.item
            let row = rows[index]
            let picture = picture?(row.assetId)
            // The cache never blocks; the synchronous lookup is for grids
            // without one (a smart album).
            let asset = picture != nil ? nil : assetAt.map { $0(index) } ?? asset(row.assetId)
            tile.show(row, asset: asset, picture: picture, photoLibrary: photoLibrary,
                      side: MacGridMetrics.tileSide(contentWidth: collectionView.bounds.width, columns: columns),
                      turns: rotations?.turns(of: row.assetId) ?? 0, fields: fields, isOnServer: onServer.contains(row.assetId), isOffline: offline.contains(row.assetId), marks: marks[row.assetId])
            return tile
        }

        /// The selected ids, kept from each change's own index paths — never
        /// re-read from the 55k paths of a select-all.
        private var selectedSet: Set<String> = []

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            selectedSet.formUnion(ids(at: indexPaths))
            reportSelection()
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            selectedSet.subtract(ids(at: indexPaths))
            reportSelection()
        }

        private func ids(at paths: some Sequence<IndexPath>) -> [String] {
            paths.compactMap { path -> String? in
                guard path.section < sections.count else { return nil }
                let index = sections[path.section].range.lowerBound + path.item
                return index < rows.count ? rows[index].assetId : nil
            }
        }

        func adopt(_ ids: Set<String>) { selectedSet = ids }

        private func reportSelection() {
            onSelection?(selectedSet)
        }

        /// In grid order, for a menu.
        private func selectedIds(_ collectionView: NSCollectionView) -> [String] {
            ids(at: collectionView.selectionIndexPaths.sorted())
        }

        var contextMenu: (([String]) -> NSMenu?)?

        /// Selects these photos and scrolls the first into view.
        func reveal(_ ids: Set<String>) {
            guard let collection, !ids.isEmpty, ids != selectedSet || collection.selectionIndexPaths.isEmpty else { return }
            let paths = indexPaths(of: ids)
            guard !paths.isEmpty else { return }
            collection.selectionIndexPaths = paths
            selectedSet = ids
            if let first = paths.min() { collection.scrollToItems(at: [first], scrollPosition: .nearestHorizontalEdge) }
        }

        private func indexPaths(of ids: Set<String>) -> Set<IndexPath> {
            guard !ids.isEmpty else { return [] }
            var paths = Set<IndexPath>()
            for (index, section) in sections.enumerated() {
                for position in section.range where ids.contains(rows[position].assetId) {
                    paths.insert(IndexPath(item: position - section.range.lowerBound, section: index))
                }
            }
            return paths
        }

        /// A right-click on a selected tile acts on the selection; on any
        /// other tile it selects that one alone first, as Finder and Photos.
        func menu(for event: NSEvent) -> NSMenu? {
            guard let collection, let contextMenu else { return nil }
            let point = collection.convert(event.locationInWindow, from: nil)
            guard let path = collection.indexPathForItem(at: point) else { return nil }
            if !collection.selectionIndexPaths.contains(path) {
                collection.selectionIndexPaths = [path]
                selectedSet = Set(ids(at: [path]))
                reportSelection()
            }
            // A huge selection is read later anyway: no sort of its paths.
            return contextMenu(selectedSet.count > MacPhotoMenu.readLimit ? Array(selectedSet) : selectedIds(collection))
        }

        // MARK: Drag (FS-18.01b §5)

        /// A drag of more than `PhotoDragType.bulkLimit` photos: the tile it
        /// starts on carries every id in one item; the others carry none.
        private var bulkDrag: (anchor: IndexPath, ids: [String])?

        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
            guard !indexPaths.isEmpty else { return false }
            bulkDrag = nil
            if PhotoDragType.isBulk(count: indexPaths.count) {
                let point = collectionView.convert(event.locationInWindow, from: nil)
                let under = collectionView.indexPathForItem(at: point).flatMap { indexPaths.contains($0) ? $0 : nil }
                bulkDrag = (under ?? indexPaths.min()!, ids(at: indexPaths))
            }
            return true
        }

        /// One pasteboard item per photo, carrying its id (`PhotoDragType`)
        /// and, where Finder or another app takes it, a file promise (AC-27);
        /// one item for them all in a drag too big for that.
        func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
            if let bulkDrag {
                return indexPath == bulkDrag.anchor ? MacPhotoBulkDrag.item(bulkDrag.ids) : nil
            }
            guard indexPath.section < sections.count else { return nil }
            let index = sections[indexPath.section].range.lowerBound + indexPath.item
            guard index < rows.count else { return nil }
            let row = rows[index]
            if let finderDrag { return finderDrag.writer(for: row) }
            let item = NSPasteboardItem()
            item.setString(row.assetId, forType: .shotDexPhoto)
            return item
        }

        func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
                            willBeginAt screenPoint: NSPoint, forItemsAt indexPaths: Set<IndexPath>) {
            let dragged = bulkDrag?.ids ?? ids(at: indexPaths)
            // A bulk drag carries no file promise: nothing for Finder to prepare.
            if bulkDrag == nil { finderDrag?.prepare(dragged) } else { MacDependencies.showToast(PhotoDragType.bulkNote) }
            if let finderDrag { MacPhotoDragSession.began(dragged, database: finderDrag.database) }
        }

        func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
                            endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation) {
            bulkDrag = nil
            MacPhotoDragSession.ended()
        }

        func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                            at indexPath: IndexPath) -> NSView {
            let header = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: MacDayHeader.identifier, for: indexPath) as! MacDayHeader
            let section = sections[indexPath.section]
            let videos = indexPath.section < sectionVideos.count ? sectionVideos[indexPath.section] : 0
            header.show(section, count: LibraryCountLine.text(shown: section.range.count, videos: videos, total: nil, isFiltered: false),
                        years: yearHeaders)
            return header
        }

        func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> NSSize {
            let side = MacGridMetrics.tileSide(contentWidth: collectionView.bounds.width, columns: columns)
            return NSSize(width: side, height: side)
        }

        func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                            referenceSizeForHeaderInSection section: Int) -> NSSize {
            NSSize(width: 0, height: showsDays ? MacGridMetrics.headerHeight : 0)
        }

        func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                            insetForSectionAt section: Int) -> NSEdgeInsets {
            NSEdgeInsets(top: showsDays ? 0 : MacGridMetrics.flatTopInset, left: MacGridMetrics.sideInset,
                         bottom: MacGridMetrics.sectionGap, right: MacGridMetrics.sideInset)
        }
    }
}

/// Re-sizes the tiles whenever the width changes. The flow layout asks
/// for item sizes once; without this a scroller appearing after the first
/// layout leaves seven tiles too wide for the row, and it wraps at six.
final class MacGridCollectionView: NSCollectionView {
    var contextMenu: ((NSEvent) -> NSMenu?)?
    /// The mark keys (. 0–5 P X U): only while the grid has the keyboard,
    /// so the same letters typed in search stay letters.
    var markKey: ((NSEvent) -> Bool)?

    var onOpen: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if markKey?(event) != true { super.keyDown(with: event) }
    }

    /// The second click of a double-click on a tile opens it; the first selected it.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, indexPathForItem(at: convert(event.locationInWindow, from: nil)) != nil { onOpen?() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenu?(event) ?? super.menu(for: event)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { collectionViewLayout?.invalidateLayout() }
    }
}

/// Grid numbers from board `Main` and FS-18 AC-30: seven columns of ~165pt at
/// 1440, 2pt gaps, 16pt from the content's edges.
enum MacGridMetrics {
    static let columns = 7
    /// An album's grid (board `MAC_AlbumDetail`): 8 at 1440.
    static let albumColumns = 8
    static let spacing: CGFloat = 2
    static let sideInset: CGFloat = 16
    static let headerHeight: CGFloat = 44
    static let sectionGap: CGFloat = 12
    /// A flat grid's gap under the bar above it (board `MAC_SmartAlbum`).
    static let flatTopInset: CGFloat = 8

    /// The smallest tile: below it a row has one column fewer instead.
    static let minimumTileSide: CGFloat = 80

    /// The columns a row really has: as many as asked, fewer where they
    /// would come out under `minimumTileSide` (a narrow window zoomed out).
    static func fittingColumns(contentWidth: CGFloat, columns: Int = columns) -> Int {
        let usable = contentWidth - sideInset * 2
        let fit = Int(((usable + spacing) / (minimumTileSide + spacing)).rounded(.down))
        return max(1, min(columns, fit))
    }

    static func tileSide(contentWidth: CGFloat, columns: Int = columns) -> CGFloat {
        let columns = fittingColumns(contentWidth: contentWidth, columns: columns)
        let usable = contentWidth - sideInset * 2 - spacing * CGFloat(columns - 1)
        return max(minimumTileSide, floor(usable / CGFloat(columns)))
    }
}

/// View › Zoom In ⌘= / Zoom Out ⌘− on the grid (FS-18.02 §1, AC-30): one
/// column fewer (bigger tiles) or one more, from the Library's 7; an album's
/// grid keeps its one column more (8 at the start, board `MAC_AlbumDetail`).
/// The count is the window's choice, kept across launches.
enum MacGridDensity {
    static let defaultsKey = "mac.library.gridColumns"
    /// Three tiles of ~390 at 1440 to twelve of ~95.
    static let columnRange = 3...12

    /// A stored count outside the range (an older build, a hand edit) comes back inside it.
    static func clamped(_ columns: Int) -> Int {
        min(columnRange.upperBound, max(columnRange.lowerBound, columns))
    }

    /// Zoom In: one column fewer; nil at the biggest tiles (the row is off).
    static func zoomedIn(_ columns: Int) -> Int? {
        let columns = clamped(columns)
        return columns > columnRange.lowerBound ? columns - 1 : nil
    }

    /// Zoom Out: one column more; nil at the smallest tiles.
    static func zoomedOut(_ columns: Int) -> Int? {
        let columns = clamped(columns)
        return columns < columnRange.upperBound ? columns + 1 : nil
    }

    /// The Library's count where it shows `isAlbum`'s grid.
    static func columns(library: Int, isAlbum: Bool) -> Int {
        let library = clamped(library)
        return isAlbum ? min(columnRange.upperBound, library + MacGridMetrics.albumColumns - MacGridMetrics.columns) : library
    }
}

/// One tile: the photo filled square, its format top-left, EXIF bottom-right
/// over a shade (board `Main`).
final class MacPhotoTile: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("MacPhotoTile")
    private let photo = NSView()
    private let badge = NSTextField(labelWithString: "")
    private let exif = NSTextField(labelWithString: "")
    /// File name and capture time, when Settings shows them: a line above the exposure.
    private let caption = NSTextField(labelWithString: "")
    /// "On server" (FS-19.07 §8): bottom-left, as on iOS.
    private let serverGlyph = NSImageView(image: NSImage(systemSymbolName: "externaldrive.fill.badge.checkmark",
                                                           accessibilityDescription: nil) ?? NSImage())
    /// Every copy is on a drive or server not connected (FS-19.01b §2): top right.
    private let offlineGlyph = NSImageView(image: NSImage(systemSymbolName: "externaldrive",
                                                            accessibilityDescription: nil) ?? NSImage())
    /// Favorite, stars, flag: bottom-left (board `MAC_LibrarySelected`).
    private let marksLabel = NSTextField(labelWithString: "")
    private lazy var marksLeading = marksLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8)
    private let shade = CAGradientLayer()
    private var requestId: PHImageRequestID?
    private weak var photoLibrary: PhotoLibraryService?
    private var assetId: String?
    /// One line of 11pt text 6pt off the bottom edge; two with a caption.
    private static let shadeHeight: CGFloat = 24
    private static let captionedShadeHeight: CGFloat = 46
    private var hasCaption = false
    /// The exposure line keeps clear of the server glyph only while it shows.
    private lazy var clearOfGlyph = exif.leadingAnchor.constraint(greaterThanOrEqualTo: serverGlyph.trailingAnchor, constant: 4)

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        photo.wantsLayer = true
        photo.layer?.contentsGravity = .resizeAspectFill
        photo.layer?.masksToBounds = true
        photo.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        // A layer-backed NSView is not flipped: y = 0 is the bottom edge, so
        // the dark end is the start point. Same 24pt band and 55% as iOS.
        shade.colors = [NSColor.black.withAlphaComponent(0.55).cgColor, NSColor.clear.cgColor]
        shade.startPoint = CGPoint(x: 0.5, y: 0)
        shade.endPoint = CGPoint(x: 0.5, y: 1)
        photo.layer?.addSublayer(shade)
        badge.font = .systemFont(ofSize: 10, weight: .bold)
        badge.textColor = .white
        badge.drawsBackground = true
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.55)
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 4
        exif.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        exif.textColor = .white
        exif.alignment = .right
        caption.font = .systemFont(ofSize: 10, weight: .semibold)
        caption.textColor = .white
        caption.alignment = .right
        // The time at the end always stays; a long name loses its front ("…04100.HEIC · 18:00").
        caption.lineBreakMode = .byTruncatingHead
        // Both lines keep their edge on a bright sky the shade barely darkens.
        marksLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        marksLabel.textColor = .white
        for label in [caption, exif, marksLabel] {
            label.wantsLayer = true
            label.shadow = {
                let shadow = NSShadow()
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
                shadow.shadowOffset = NSSize(width: 0, height: -1)
                shadow.shadowBlurRadius = 2
                return shadow
            }()
        }
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        serverGlyph.contentTintColor = .white
        serverGlyph.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        offlineGlyph.contentTintColor = .white
        offlineGlyph.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
        offlineGlyph.wantsLayer = true
        offlineGlyph.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        offlineGlyph.layer?.cornerRadius = 9
        for subview in [photo, badge, caption, exif, serverGlyph, offlineGlyph, marksLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            photo.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            photo.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            photo.topAnchor.constraint(equalTo: view.topAnchor),
            photo.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            badge.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            badge.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            exif.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            exif.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            exif.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 8),
            caption.trailingAnchor.constraint(equalTo: exif.trailingAnchor),
            caption.bottomAnchor.constraint(equalTo: exif.topAnchor, constant: -1),
            caption.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 8),
            serverGlyph.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            serverGlyph.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            offlineGlyph.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            offlineGlyph.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            offlineGlyph.widthAnchor.constraint(equalToConstant: 18),
            offlineGlyph.heightAnchor.constraint(equalToConstant: 18),
            marksLeading,
            marksLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = CGRect(x: 0, y: 0, width: view.bounds.width,
                             height: hasCaption ? Self.captionedShadeHeight : Self.shadeHeight)
        CATransaction.commit()
    }

    override var isSelected: Bool {
        didSet {
            view.layer?.borderWidth = isSelected ? 3 : 0
            view.layer?.borderColor = NSColor(MacTheme.accent).cgColor
        }
    }

    /// A picture is set or on its way; false while the asset is unresolved.
    private(set) var hasPicture = false

    func show(_ row: LibraryGridItem, asset: PHAsset?, picture: CGImage?, photoLibrary: PhotoLibraryService?, side: CGFloat,
              turns: Int = 0, fields: ThumbnailInfoFields, isOnServer: Bool = false, isOffline: Bool = false,
              marks: LibraryTableQueries.Details? = nil) {
        hasPicture = picture != nil || asset != nil
        // A reused tile drops a late result by its asset id, below.
        requestId = nil
        photo.layer?.contents = nil
        assetId = row.assetId
        self.photoLibrary = photoLibrary
        showInfo(row, side: side, fields: fields, isOnServer: isOnServer, isOffline: isOffline, marks: marks)
        let name = row.originalFilename ?? String(localized: "Photo", comment: "Mac grid: a photo with no file name")
        view.setAccessibilityLabel(isOffline
            ? String(localized: "\(name), Offline", comment: "Mac grid: VoiceOver label of a photo only on a source not connected")
            : isOnServer
            ? String(localized: "\(name), On server", comment: "Mac grid: VoiceOver label of a photo that is on a server")
            : name)
        if let picture {
            photo.layer?.contents = MacQuarterTurn.image(picture, turns: turns)
            return
        }
        guard let asset, let photoLibrary else { return }
        let scale = view.window?.backingScaleFactor ?? 2
        let pixels = CGSize(width: side * scale, height: side * scale)
        let id = row.assetId
        requestId = photoLibrary.requestThumbnail(for: asset, targetSize: pixels, allowNetwork: false) { [weak self] image, _ in
            guard let self, self.assetId == id, let image, let cgImage = image.cgImage else { return }
            self.photo.layer?.contents = MacQuarterTurn.image(cgImage, turns: turns)
        }
    }

    /// Badge, caption, exposure line and server glyph — everything over the
    /// picture; Settings changing them redraws only this.
    func showInfo(_ row: LibraryGridItem, side: CGFloat, fields: ThumbnailInfoFields, isOnServer: Bool, isOffline: Bool = false,
                  marks: LibraryTableQueries.Details? = nil) {
        let marksText = MacTileMarks.text(marks)
        marksLabel.attributedStringValue = marksText
        // A reject stays visible, dimmed (board `MAC_LibrarySelected`).
        photo.alphaValue = marks?.flag == .reject ? 0.45 : 1
        view.setAccessibilityValue(MacTileMarks.spoken(marks))
        marksLabel.isHidden = marksText.length == 0
        let glyph = isOnServer ? serverGlyph.intrinsicContentSize.width : 0
        marksLeading.constant = isOnServer ? 8 + glyph + 4 : 8
        let marksWidth = marksLabel.isHidden ? 0 : marksText.size().width
        let leftWidth = glyph + (isOnServer && marksWidth > 0 ? 4 : 0) + marksWidth
        offlineGlyph.isHidden = !isOffline
        let format = MacPhotoTile.format(of: row.originalFilename)
        badge.stringValue = format.map { " \($0) " } ?? ""
        badge.isHidden = format == nil || !fields.showsFileTypeBadge
        clearOfGlyph.isActive = isOnServer
        let font = exif.font ?? .systemFont(ofSize: 11)
        exif.stringValue = ThumbnailInfoFields.fitted(
            fields.exposureFragments(for: row),
            width: { Double(($0 as NSString).size(withAttributes: [.font: font]).width) },
            within: ThumbnailInfoFields.room(side: Double(side), glyphWidth: leftWidth > 0 ? Double(leftWidth) : nil))
        caption.stringValue = fields.caption(for: row) ?? ""
        caption.isHidden = caption.stringValue.isEmpty
        hasCaption = !caption.isHidden
        view.needsLayout = true
        serverGlyph.isHidden = !isOnServer
        shade.isHidden = exif.stringValue.isEmpty && caption.isHidden && !isOnServer && marksLabel.isHidden
    }

    /// `HEIC`, `RAW`, `JPG`, `MOV` — the extension, RAW formats as one word.
    static func format(of filename: String?) -> String? {
        guard let ext = filename.map({ ($0 as NSString).pathExtension.uppercased() }), !ext.isEmpty else { return nil }
        let raw: Set<String> = ["ARW", "CR2", "CR3", "NEF", "RAF", "ORF", "RW2", "DNG", "PEF", "SRW"]
        if raw.contains(ext) { return "RAW" }
        return ext == "JPEG" ? "JPG" : ext
    }
}

/// "Monday, September 28" over the day's photos, count on the right.
final class MacDayHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("MacDayHeader")
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        count.textColor = .secondaryLabelColor
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for label in [title, detail, count] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MacGridMetrics.sideInset + 4),
            title.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MacGridMetrics.sideInset),
            count.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            detail.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 8),
            detail.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `count`: "48 photos", "3 photos · 2 videos" — the toolbar line's words.
    func show(_ section: PhotoGridSection, count: String, years: MacYearHeaders? = nil) {
        detail.stringValue = ""
        switch section.kind {
        case .date(let date):
            if let years {
                title.stringValue = date.formatted(.dateTime.year())
                detail.stringValue = years.detail(for: date)
            } else {
                title.stringValue = date.formatted(.dateTime.weekday(.wide).month(.wide).day())
            }
        case .undated: title.stringValue = String(localized: "No Date", comment: "Mac grid: header of photos with no capture date")
        }
        self.count.stringValue = count
    }
}

/// On This Day's section words: how long ago, and where most of that
/// year's photos were taken when the index knows.
struct MacYearHeaders: Equatable {
    /// This year, in the user's calendar: "5 years ago" counts from it.
    var currentYear: Int
    /// "5 years ago" is true only of today; another day shows the place alone.
    var showsAge = true
    /// "Hanoi, Vietnam" per year, read off the main actor.
    var places: [Int: String] = [:]

    func detail(for date: Date) -> String {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        // By calendar year, as the section is: "1 year ago", "5 years ago".
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .numeric
        formatter.unitsStyle = .full
        let words = formatter.localizedString(from: DateComponents(year: year - currentYear))
        let place = places[year]
        guard showsAge else { return place ?? "" }
        guard let place else { return words }
        return words + " · " + place
    }
}

extension MacTileMarks {
    /// "4 stars, Picked, Favorite" for VoiceOver.
    static func spoken(_ marks: LibraryTableQueries.Details?) -> String? {
        guard let marks else { return nil }
        var words: [String] = []
        if marks.rating > 0 { words.append(MarkCopy.starsAccessibility(marks.rating)) }
        if let flag = marks.flag { words.append(MarkCopy.flagWord(flag)) }
        if marks.isFavorite { words.append(String(localized: "Favorite", comment: "Mac grid: VoiceOver, a favorite photo")) }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }
}

/// A tile's marks as one run of white text: ♥, ★3, then a flag or ✕ for a
/// reject — the order the board draws them.
enum MacTileMarks {
    /// Each glyph made once: a tile is configured on every scroll.
    @MainActor private static var glyphs: [String: NSAttributedString] = [:]

    @MainActor private static func glyph(_ name: String) -> NSAttributedString? {
        if let cached = glyphs[name] { return cached }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold).applying(.init(paletteColors: [.white]))) else { return nil }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: -1, width: image.size.width, height: image.size.height)
        let text = NSAttributedString(attachment: attachment)
        glyphs[name] = text
        return text
    }

    @MainActor static func text(_ marks: LibraryTableQueries.Details?) -> NSAttributedString {
        guard let marks else { return NSAttributedString() }
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let result = NSMutableAttributedString()
        func symbol(_ name: String) {
            guard let attachment = glyph(name) else { return }
            if result.length > 0 { result.append(NSAttributedString(string: " ")) }
            result.append(attachment)
        }
        switch marks.flag {
        case .pick: symbol("flag.fill")
        case .reject: symbol("xmark")
        case nil: break
        }
        if marks.isFavorite { symbol("heart.fill") }
        if marks.rating > 0 {
            symbol("star.fill")
            result.append(NSAttributedString(string: "\u{2009}\(marks.rating)"))
        }
        result.addAttributes([.font: font, .foregroundColor: NSColor.white], range: NSRange(location: 0, length: result.length))
        return result
    }
}
