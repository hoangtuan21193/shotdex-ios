#if os(iOS)
import GameController
import Photos
import SwiftUI
import UIKit

/// The Library as a table (FS-21.02 §1, board `IP_LibraryList`; on the phone
/// FS-21.01b §5): a header of sortable columns — Name · Date · Camera · Lens
/// · Focal · Aperture · Shutter · ISO · Rating — over 44pt rows, and a tick
/// column while selecting. Narrower than `LibraryListLayout.compactWidth`
/// (a phone) the rows go two-line and a Sort menu stands in for the header.
///
/// Rows are the Library's own (`LibraryModel.items`, the grid's filter and
/// order), the extra columns one whole-library read off the main actor
/// (`LibraryTableQueries`, the Mac's). A column the library sorts in SQL
/// (Date, Focal, Aperture, Shutter, ISO) sets the library's order, so the
/// grid follows; Name, Camera, Lens and Rating sort here (`LibraryListSort`).
struct LibraryListView: View {
    let model: LibraryModel
    let isSelecting: Bool
    let photoLibrary: PhotoLibraryService
    let database: AppDatabase
    let viewerLink: PhotoViewerLink
    var bottomInset: CGFloat = 0
    /// The iPad frame: ⌘/⇧-click, the keys and the header tick (row 22f4).
    var isInFrame = false
    let onOpen: (String) -> Void
    let onToggle: (String) -> Void
    /// ⌘- or ⇧-click (and Space): `order` is every row's photo, top down.
    var onModifierTap: ((String, ModifierTapSelection.Modifier, _ order: () -> [String]) -> Void)? = nil
    var onSelectAll: () -> Void = {}
    var onDeselectAll: () -> Void = {}
    var onEndSelection: () -> Void = {}
    let contextMenu: (String) -> UIMenu?
    /// Right-click on a picked row: the selection's menu.
    var selectionMenu: () -> UIMenu? = { nil }

    @Environment(PhotoMarks.self) private var photoMarks: PhotoMarks?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(LibraryViewMode.listSortKey) private var storedLocalSort = ""
    @State private var details: [String: LibraryTableQueries.Details] = [:]
    /// Bumped on every read of `details` (a count is not a version: a star
    /// or an index run leaves it the same).
    @State private var detailsGeneration = 0
    @State private var sorted = LibraryListOrder()
    @State private var width: CGFloat = 0

    /// A Name, Camera, Lens or Rating order, while the library is still in
    /// the order it was made over.
    private var localSort: LibraryListSort? {
        LibraryListSort.restored(storedLocalSort, librarySort: model.sort)
    }

    /// The order the header shows: a local one, else the library's.
    private var shownSort: LibraryListSort? { localSort ?? LibraryListSort.following(model.appliedSort) }

    /// A place with an order of its own (On This Day): the library's
    /// columns cannot re-sort it, and must not change the Library's saved order.
    private var hasFixedOrder: Bool { model.place?.fixedSort != nil }

    var body: some View {
        let layout = LibraryListLayout.resolve(width: Double(width), isSelecting: isSelecting,
                                               forcesCompact: dynamicTypeSize.isAccessibilitySize)
        let local = localSort
        VStack(spacing: 0) {
            if width > 0 {
                if layout.isCompact {
                    compactSortBar
                } else {
                    LibraryListHeader(layout: layout, sort: shownSort, isEnabled: { !hasFixedOrder || $0.sortOption(ascending: true) == nil },
                                      tick: isSelecting && isInFrame
                                          ? LibraryListHeaderTick(selected: model.selectedIds.count, total: model.items.count) : nil,
                                      tickValue: String(localized: "\(model.selectedIds.count) of \(model.items.count) selected",
                                                        comment: "VoiceOver: the list header's select-all tick, e.g. 3 of 102 selected"),
                                      onTick: { $0.tapSelectsAll ? onSelectAll() : onDeselectAll() },
                                      onTap: tap)
                }
            }
            LibraryListTable(
                model: model,
                // Positions only while they are for these very photos; until
                // then (and with no local sort) the rows map straight onto
                // the library's order, so no row ever points at another photo.
                order: local != nil && sorted.matches(model, sort: local) ? sorted : nil,
                details: details,
                detailsGeneration: detailsGeneration,
                refreshGeneration: model.contentRefreshGeneration,
                marksVersion: photoMarks?.version ?? 0,
                layout: layout,
                isSelecting: isSelecting,
                selectionVersion: model.selectionVersion,
                photoLibrary: photoLibrary,
                photoMarks: photoMarks,
                viewerLink: viewerLink,
                bottomInset: bottomInset,
                isInFrame: isInFrame,
                onOpen: onOpen,
                onToggle: onToggle,
                onModifierTap: onModifierTap,
                onSelectAll: onSelectAll,
                onDeselectAll: onDeselectAll,
                onEndSelection: onEndSelection,
                contextMenu: contextMenu,
                selectionMenu: selectionMenu
            )
            .ignoresSafeArea(edges: .bottom)
            .accessibilityLabel(String(localized: "Photos", comment: "VoiceOver: the Library list's rows"))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The extra columns: once per new set of photos or index refresh.
        // Stars come from `PhotoMarks` (in memory), not a 55k re-read per key.
        // Library-wide: a filter or a Sort By does not need it again — new
        // photos (Photos' change token) and an index refresh do.
        .task(id: LibraryListDetailsKey(content: photoLibrary.assetChangeToken, refresh: model.contentRefreshGeneration)) {
            let queries = LibraryTableQueries(database: database)
            guard let read = try? await queries.details(), !Task.isCancelled else { return }
            details = read
            detailsGeneration &+= 1
        }
        // A local order, off the main actor. Name needs no details; Camera,
        // Lens and Rating are sorted again once they are read.
        .task(id: LibraryListOrderKey(content: model.contentGeneration, count: model.items.count, sort: local,
                                      details: local?.column == .name ? 0 : detailsGeneration)) {
            guard let local else { return }
            let items = model.items, details = details, generation = model.contentGeneration
            let positions = await Task.detached(priority: .userInitiated) {
                LibraryListSort.order(items, local: local, details: details)
            }.value
            guard !Task.isCancelled else { return }
            sorted = LibraryListOrder(positions: positions, contentGeneration: generation, sort: local, version: sorted.version &+ 1)
        }
    }

    private func tap(_ column: LibraryListColumn) {
        let next = LibraryListSort.tapping(column, current: shownSort)
        if let order = next.libraryOrder {
            guard !hasFixedOrder else { return }
            storedLocalSort = ""
            model.sort = order
        } else {
            storedLocalSort = next.storageValue(over: model.sort)
        }
    }

    /// The phone's header: one menu naming the order, its rows the columns.
    private var compactSortBar: some View {
        HStack {
            Menu {
                ForEach(LibraryListColumn.touchColumns, id: \.self) { column in
                    Button {
                        tap(column)
                    } label: {
                        if shownSort?.column == column {
                            Label(column.title, systemImage: shownSort?.ascending == true ? "chevron.up" : "chevron.down")
                        } else {
                            Text(column.title)
                        }
                    }
                    .disabled(hasFixedOrder && column.sortOption(ascending: true) != nil)
                    .accessibilityAddTraits(shownSort?.column == column ? .isSelected : [])
                }
            } label: {
                HStack(spacing: AppTheme.Spacing.xs) {
                    Text(sortLine)
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: shownSort?.ascending == true ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityLabel(sortLine)
            .accessibilityValue(shownSort.map { $0.ascending
                ? String(localized: "Ascending", comment: "VoiceOver: the list's sort runs lowest first")
                : String(localized: "Descending", comment: "VoiceOver: the list's sort runs highest first") } ?? "")
            .accessibilityHint(String(localized: "Chooses the column the list is sorted by", comment: "VoiceOver hint on the phone list's sort menu"))
        }
        .padding(.horizontal, AppTheme.Size.screenMargin)
        .background(.bar)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var sortLine: String {
        guard let shownSort else { return model.appliedSort.displayName }
        return String(localized: "Sorted by \(shownSort.column.title)", comment: "Phone Library list: the sort menu's label, e.g. Sorted by Date")
    }
}

/// The column header (board `IP_LibraryList`: 36pt, 13 semibold secondary,
/// the sorted column in primary with a chevron). Every title is a button.
private struct LibraryListHeader: View {
    @Environment(\.theme) private var theme
    let layout: LibraryListLayout
    let sort: LibraryListSort?
    let isEnabled: (LibraryListColumn) -> Bool
    /// Selecting in the frame: the tick over the rows' tick column.
    let tick: LibraryListHeaderTick?
    /// "3 of 102 selected", for VoiceOver.
    var tickValue = ""
    let onTick: (LibraryListHeaderTick) -> Void
    let onTap: (LibraryListColumn) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let tick, layout.tickWidth > 0 {
                tickButton(tick)
            }
            ForEach(layout.cells, id: \.column) { cell in
                let isSorted = sort?.column == cell.column
                Button {
                    onTap(cell.column)
                } label: {
                    HStack(spacing: 3) {
                        if cell.column.isNumeric { Spacer(minLength: 0) }
                        Text(cell.column.title)
                            .lineLimit(1)
                        if isSorted {
                            Image(systemName: sort?.ascending == true ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        if !cell.column.isNumeric { Spacer(minLength: 0) }
                    }
                    // Proportional, not mono: the fixed columns (Aperture
                    // in 72pt) were sized for these words with a sort chevron.
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isSorted ? .primary : .secondary)
                    .padding(.horizontal, AppTheme.Spacing.xs)
                    .padding(.leading, cell.column == .name ? LibraryListLayout.thumbnailSide + LibraryListLayout.thumbnailGap - AppTheme.Spacing.xs : 0)
                    .frame(width: cell.width, height: LibraryListLayout.headerHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .disabled(!isEnabled(cell.column))
                .accessibilityLabel(label(cell.column, isSorted: isSorted))
                .accessibilityAddTraits(isSorted ? .isSelected : [])
                .offset(x: cell.x)
            }
        }
        .frame(height: LibraryListLayout.headerHeight)
        .background(.bar)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Board `IP_LibraryList`: the rows' circle, a dash while some rows are
    /// picked, filled when all are. Tap: pick every row, or none.
    private func tickButton(_ tick: LibraryListHeaderTick) -> some View {
        Button {
            onTick(tick)
        } label: {
            Image(systemName: Self.symbol(tick))
            .font(.title3)
            .foregroundStyle(tick == .none ? AnyShapeStyle(.secondary) : AnyShapeStyle(theme.accent))
            .frame(width: LibraryListLayout.tickColumnWidth, height: LibraryListLayout.headerHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(tick.tapSelectsAll
            ? AppCommand.selectAll.title
            : AppCommand.deselectAll.title)
        .accessibilityValue(tickValue)
    }

    private static func symbol(_ tick: LibraryListHeaderTick) -> String {
        switch tick {
        case .none: "circle"
        case .some: "minus.circle.fill"
        case .all: "checkmark.circle.fill"
        }
    }

    private func label(_ column: LibraryListColumn, isSorted: Bool) -> String {
        guard isSorted, let sort else {
            return String(localized: "Sort by \(column.title)", comment: "VoiceOver: a list column header that sorts by it")
        }
        return sort.ascending
            ? String(localized: "Sort by \(column.title), ascending", comment: "VoiceOver: the list's sorted column header, lowest first")
            : String(localized: "Sort by \(column.title), descending", comment: "VoiceOver: the list's sorted column header, highest first")
    }
}

/// A local order's row positions, and what they were sorted from.
struct LibraryListOrder {
    var positions: [Int] = []
    /// Each item's row (the inverse of `positions`), for the viewer's link.
    var rowOfItem: [Int] = []
    var contentGeneration = -1
    var sort: LibraryListSort?
    /// Bumped on every result: a re-sort of the same photos by the same
    /// column (details landed) must still reach the rows.
    var version = 0

    init() {}

    init(positions: [Int], contentGeneration: Int, sort: LibraryListSort, version: Int) {
        self.version = version
        self.positions = positions
        var rows = [Int](repeating: 0, count: positions.count)
        for (row, index) in positions.enumerated() where rows.indices.contains(index) { rows[index] = row }
        rowOfItem = rows
        self.contentGeneration = contentGeneration
        self.sort = sort
    }

    @MainActor
    func matches(_ model: LibraryModel, sort local: LibraryListSort?) -> Bool {
        sort == local && contentGeneration == model.contentGeneration && positions.count == model.items.count
    }
}

private struct LibraryListDetailsKey: Hashable {
    let content: Int
    let refresh: Int
}

private struct LibraryListOrderKey: Hashable {
    let content: Int
    let count: Int
    let sort: LibraryListSort?
    let details: Int
}

/// The rows: a collection view, so 55k rows cost what is on screen, and a
/// long press gets the tile's own menu (`PhotoTileContextMenu`).
private struct LibraryListTable: UIViewRepresentable {
    /// Read by the coordinator to hand each cell its theme.
    @Environment(\.theme) var theme
    let model: LibraryModel
    /// A local order for exactly `model.items`, or nil: the library's order.
    let order: LibraryListOrder?
    let details: [String: LibraryTableQueries.Details]
    let detailsGeneration: Int
    let refreshGeneration: Int
    let marksVersion: Int
    let layout: LibraryListLayout
    let isSelecting: Bool
    let selectionVersion: Int
    let photoLibrary: PhotoLibraryService
    let photoMarks: PhotoMarks?
    let viewerLink: PhotoViewerLink
    let bottomInset: CGFloat
    let isInFrame: Bool
    let onOpen: (String) -> Void
    let onToggle: (String) -> Void
    let onModifierTap: ((String, ModifierTapSelection.Modifier, _ order: () -> [String]) -> Void)?
    let onSelectAll: () -> Void
    let onDeselectAll: () -> Void
    let onEndSelection: () -> Void
    let contextMenu: (String) -> UIMenu?
    let selectionMenu: () -> UIMenu?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let flow = UICollectionViewFlowLayout()
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        let view = LibraryListCollectionView(frame: .zero, collectionViewLayout: flow)
        view.backgroundColor = theme.uiColor(theme.page)
        view.alwaysBounceVertical = true
        view.contentInsetAdjustmentBehavior = .always
        // As the grid: with a keyboard attached, UIKit's focus walk over the
        // visible cells took most of the main thread (trace 2026-11-14).
        view.allowsFocus = false
        view.register(LibraryListCell.self, forCellWithReuseIdentifier: LibraryListCell.reuseIdentifier)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        view.keyHandler = context.coordinator
        context.coordinator.collectionView = view
        context.coordinator.installModifierProbe(on: view)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        view.backgroundColor = theme.uiColor(theme.page)
        let coordinator = context.coordinator
        coordinator.parent = self
        view.contentInset.bottom = bottomInset
        view.verticalScrollIndicatorInsets.bottom = bottomInset
        // Every update, as the grid does: whichever of the two was built last
        // holds the link and the asset signal; closures of a list that is gone
        // hold it weakly and answer nothing.
        coordinator.register(link: viewerLink, signal: model.assetLoadSignal)
        if let view = view as? LibraryListCollectionView {
            view.tracksKeys = isInFrame
            // Back in the chain once a field or a sheet let the keys go
            // (search, then Esc, then ↑) — only while nothing else holds them.
            view.claimKeysIfFree()
        }
        coordinator.apply(self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate,
        LibraryListKeyHandler {
        var parent: LibraryListTable?
        weak var collectionView: UICollectionView?
        /// The keyboard's row (↑ ↓, Return, Space), by photo so a re-sort
        /// keeps it on the same photo.
        private var cursorId: String?
        private var modifierProbe: UITapGestureRecognizer?
        /// The modifier keys of the last touch to land on the list.
        private var lastTouchModifiers: UIKeyModifierFlags = []
        private var rowsKey: RowsKey?
        private var appliedLayout: LibraryListLayout?
        private var appliedCellKey: CellKey?
        private var rowCount = 0
        /// The selection as a set, built once per selection version.
        private(set) var selected: Set<String> = []

        private struct RowsKey: Equatable {
            let content: Int
            let count: Int
            let order: Int?
            let sort: LibraryListSort?
        }

        private struct CellKey: Equatable {
            let details: Int
            let refresh: Int
            let marks: Int
            let selection: Int
            let isSelecting: Bool
        }

        func register(link: PhotoViewerLink, signal: GridAssetLoadSignal) {
            link.frameProvider = { [weak self] id in self?.thumbnailFrame(for: id) }
            link.revealer = { [weak self] id in
                self?.reveal(id, at: .centeredVertically)
                self?.recordPlace()
            }
            link.jumper = { [weak self] id in
                self?.reveal(id, at: .top)
                self?.recordPlace()
            }
            link.placer = { [weak self] id in self?.place(id) ?? false }
            // Assets arrive in chunks: the rows on screen draw their thumbnails.
            signal.handler = { [weak self] in self?.reconfigureVisible() }
        }

        func apply(_ table: LibraryListTable) {
            guard let collectionView, let flow = collectionView.collectionViewLayout as? UICollectionViewFlowLayout else { return }
            let rows = RowsKey(content: table.model.contentGeneration, count: table.model.items.count,
                               order: table.order?.version, sort: table.order?.sort)
            let cells = CellKey(details: table.detailsGeneration, refresh: table.refreshGeneration, marks: table.marksVersion,
                                selection: table.selectionVersion, isSelecting: table.isSelecting)
            if cells.selection != appliedCellKey?.selection { selected = Set(table.model.selectedIds) }
            let height = table.layout.isCompact ? Self.compactRowHeight : LibraryListLayout.rowHeight
            let width = collectionView.bounds.width
            if flow.itemSize.height != height || (width > 0 && flow.itemSize.width != width) {
                // A fixed size, not a size per row: 55k delegate calls a layout.
                flow.itemSize = CGSize(width: max(width, 1), height: height)
            }
            if rows != rowsKey {
                rowsKey = rows
                appliedLayout = table.layout
                appliedCellKey = cells
                rowCount = table.model.items.count
                collectionView.reloadData()
                return
            }
            if table.layout != appliedLayout || cells != appliedCellKey {
                // Columns moved (a resize) or what rows show changed: the rows on
                // screen redraw in place, thumbnails kept.
                appliedLayout = table.layout
                appliedCellKey = cells
                reconfigureVisible()
            }
        }

        /// Two lines of text and their margins at the current text size.
        static var compactRowHeight: CGFloat {
            max(LibraryListLayout.compactRowHeight, UIFontMetrics.default.scaledValue(for: LibraryListLayout.compactRowHeight))
        }

        private func reconfigureVisible() {
            guard let collectionView, let parent else { return }
            for indexPath in collectionView.indexPathsForVisibleItems {
                if let cell = collectionView.cellForItem(at: indexPath) as? LibraryListCell {
                    configure(cell, row: indexPath.item, parent: parent)
                }
            }
        }

        /// The item a row shows: the local order's, else the library's own
        /// (bottom-anchored, so newest-first is the array turned round).
        private func itemIndex(row: Int) -> Int? {
            guard let parent, row >= 0, row < rowCount, rowCount == parent.model.items.count else { return nil }
            if let order = parent.order { return order.positions.indices.contains(row) ? order.positions[row] : nil }
            return rowCount - 1 - row
        }

        private func row(of assetId: String) -> Int? {
            guard let parent, let index = parent.model.index(of: assetId) else { return nil }
            if let order = parent.order { return order.rowOfItem.indices.contains(index) ? order.rowOfItem[index] : nil }
            return rowCount - 1 - index
        }

        private func reveal(_ assetId: String, at position: UICollectionView.ScrollPosition) {
            guard let collectionView, let row = row(of: assetId), row < rowCount else { return }
            let indexPath = IndexPath(item: row, section: 0)
            if position == .top || !collectionView.indexPathsForVisibleItems.contains(indexPath) {
                scroll(toRow: indexPath.item, at: position)
                collectionView.layoutIfNeeded()
            }
        }

        private func thumbnailFrame(for assetId: String) -> CGRect? {
            guard let collectionView, let row = row(of: assetId),
                  let cell = collectionView.cellForItem(at: IndexPath(item: row, section: 0)) as? LibraryListCell
            else { return nil }
            return cell.thumbnailView.convert(cell.thumbnailView.bounds, to: nil)
        }

        // MARK: Data source

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { rowCount }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: LibraryListCell.reuseIdentifier, for: indexPath)
            if let cell = cell as? LibraryListCell, let parent { configure(cell, row: indexPath.item, parent: parent) }
            return cell
        }

        private func configure(_ cell: LibraryListCell, row: Int, parent: LibraryListTable) {
            guard let index = itemIndex(row: row) else {
                cell.clear()
                return
            }
            cell.theme = parent.theme
            let item = parent.model.items[index]
            var details = parent.details[item.assetId]
            // Stars set a moment ago are in memory before the database has them.
            if let marks = parent.photoMarks {
                let stored = details?.rating ?? 0
                let rating = marks.rating(for: item.assetId, photosRating: stored)
                if details == nil, rating > 0 {
                    details = LibraryTableQueries.Details(camera: nil, lens: nil, rating: rating, sourceName: nil, sourceKind: nil)
                } else {
                    details?.rating = rating
                }
            }
            cell.configure(
                item: item,
                details: details,
                layout: parent.layout,
                isSelecting: parent.isSelecting,
                isSelected: selected.contains(item.assetId),
                isCursor: cursorId == item.assetId && parent.isInFrame,
                asset: parent.model.asset(atFlatIndex: index),
                photoLibrary: parent.photoLibrary
            )
        }

        // MARK: Taps and the menu

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            guard let parent, let index = itemIndex(row: indexPath.item) else { return }
            let id = parent.model.items[index].assetId
            // ⌘ or ⇧ held through the click: the frame's modified tap
            // (FS-21.01 §5, AC-44/45 in the list), never the plain one.
            let modifier = heldModifier()
            lastTouchModifiers = []
            moveCursor(to: id)
            if let onModifierTap = parent.onModifierTap, let modifier {
                onModifierTap(id, modifier) { [weak self] in self?.rowOrder() ?? [] }
                return
            }
            if parent.isSelecting { parent.onToggle(id) } else { parent.onOpen(id) }
        }

        func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                            point: CGPoint) -> UIContextMenuConfiguration? {
            // The phone keeps no menu while selecting (as its grid).
            guard let parent, indexPaths.count == 1, parent.isInFrame || !parent.isSelecting,
                  let index = itemIndex(row: indexPaths[0].item) else { return nil }
            let id = parent.model.items[index].assetId
            // The keyboard's row follows the click, so the ring and the menu agree.
            if parent.isInFrame { moveCursor(to: id) }
            // A picked row stands for the selection (Finder, Files): its menu
            // acts on every picked photo. An unpicked row keeps its own.
            if parent.isSelecting, selected.contains(id) {
                return UIContextMenuConfiguration(identifier: "selection" as NSString, previewProvider: nil) { _ in
                    parent.selectionMenu()
                }
            }
            return UIContextMenuConfiguration(identifier: id as NSString, previewProvider: nil) { _ in
                parent.contextMenu(id)
            }
        }

        // MARK: ⌘/⇧-click

        func installModifierProbe(on view: UICollectionView) {
            // A probe that never recognizes: it reads the keys held as each
            // touch lands, for `didSelectItemAt` (the grid's way).
            let probe = UITapGestureRecognizer()
            probe.delegate = self
            probe.cancelsTouchesInView = false
            view.addGestureRecognizer(probe)
            modifierProbe = probe
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            guard gestureRecognizer === modifierProbe else { return true }
            lastTouchModifiers = event.modifierFlags
            (collectionView as? LibraryListCollectionView)?.claimKeysIfNeeded()
            return false
        }

        /// The touch's keys, else the keys' own presses, else the hardware
        /// keyboard's state (a synthesized click carries no flags).
        private func heldModifier() -> ModifierTapSelection.Modifier? {
            guard parent?.onModifierTap != nil else { return nil }
            for flags in [lastTouchModifiers, (collectionView as? LibraryListCollectionView)?.heldModifiers ?? []] {
                if flags.contains(.command) { return .command }
                if flags.contains(.shift) { return .shift }
            }
            guard let keyboard = GCKeyboard.coalesced?.keyboardInput else { return nil }
            func pressed(_ codes: [GCKeyCode]) -> Bool { codes.contains { keyboard.button(forKeyCode: $0)?.isPressed == true } }
            if pressed([.leftGUI, .rightGUI]) { return .command }
            if pressed([.leftShift, .rightShift]) { return .shift }
            return nil
        }

        /// Every row's photo, top down: a ⇧-click's run follows the rows
        /// on screen, not the library's order under a local sort.
        private func rowOrder() -> [String] {
            guard let parent else { return [] }
            return (0..<rowCount).compactMap { itemIndex(row: $0) }.map { parent.model.items[$0].assetId }
        }

        // MARK: Keys (row 22f4)

        func action(for key: LibraryListKey) -> LibraryListKeyAction {
            guard let parent, parent.isInFrame else { return .none }
            return LibraryListKeyboard.action(for: key, cursor: cursorId.flatMap(row(of:)), rowCount: rowCount,
                                              isSelecting: parent.isSelecting, firstVisibleRow: firstVisibleRow())
        }

        func perform(_ key: LibraryListKey) {
            guard let parent else { return }
            switch action(for: key) {
            case .moveCursor(let row):
                guard let index = itemIndex(row: row) else { return }
                moveCursor(to: parent.model.items[index].assetId)
                scrollToShow(row: row)
            case .open(let row):
                guard let index = itemIndex(row: row) else { return }
                parent.onOpen(parent.model.items[index].assetId)
            case .toggle(let row):
                guard let index = itemIndex(row: row) else { return }
                let id = parent.model.items[index].assetId
                if let onModifierTap = parent.onModifierTap {
                    // ⌘'s rule: starts a selection of this row, or toggles it.
                    onModifierTap(id, .command) { [weak self] in self?.rowOrder() ?? [] }
                } else {
                    parent.onToggle(id)
                }
            case .selectAll: parent.onSelectAll()
            case .deselectAll: parent.onDeselectAll()
            case .endSelection: parent.onEndSelection()
            case .clearCursor: moveCursor(to: nil)
            case .none: break
            }
        }

        private func moveCursor(to id: String?) {
            guard id != cursorId else { return }
            let old = cursorId
            cursorId = id
            guard let collectionView, let parent else { return }
            for changed in [old, id].compactMap({ $0 }) {
                guard let row = row(of: changed),
                      let cell = collectionView.cellForItem(at: IndexPath(item: row, section: 0)) as? LibraryListCell
                else { continue }
                configure(cell, row: row, parent: parent)
            }
        }

        /// The top row wholly on screen, under the header and the toolbar.
        private func firstVisibleRow() -> Int? {
            guard let collectionView else { return nil }
            let visible = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
            return collectionView.indexPathsForVisibleItems
                .filter { collectionView.layoutAttributesForItem(at: $0).map { visible.contains($0.frame) } ?? false }
                .map(\.item).min()
        }

        private func scrollToShow(row: Int) {
            guard let collectionView, let frame = collectionView.layoutAttributesForItem(at: IndexPath(item: row, section: 0))?.frame
            else { return }
            let visible = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
            guard !visible.contains(frame) else { return }
            scroll(toRow: row, at: frame.minY < visible.minY ? .top : .bottom)
            recordPlace()
        }

        /// Vertical only: `scrollToItem` also moves x to line the row up with
        /// the insets, and the full-width rows slid sideways under the header
        /// (measured, landscape 1376). Clamped to the content.
        private func scroll(toRow row: Int, at position: UICollectionView.ScrollPosition) {
            guard let collectionView,
                  let frame = collectionView.layoutAttributesForItem(at: IndexPath(item: row, section: 0))?.frame else { return }
            let inset = collectionView.adjustedContentInset
            let visibleHeight = collectionView.bounds.height - inset.top - inset.bottom
            let y: CGFloat = switch position {
            case .top: frame.minY - inset.top
            case .bottom: frame.maxY - visibleHeight - inset.top
            default: frame.midY - visibleHeight / 2 - inset.top
            }
            let maxY = max(-inset.top, collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
            collectionView.setContentOffset(CGPoint(x: -inset.left, y: min(max(y, -inset.top), maxY)), animated: false)
        }

        // MARK: Place (Grid ↔ List)

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { recordPlace() }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { recordPlace() }

        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) { recordPlace() }

        /// The photo in the middle of the screen; nil at the top, the newest
        /// end, where the grid opens anyway.
        private func recordPlace() {
            guard let collectionView, let parent else { return }
            let inset = collectionView.adjustedContentInset
            // At the top under the library's own order: the newest end, where
            // the grid opens anyway. A local sort's top is somewhere else.
            guard collectionView.contentOffset.y + inset.top > 1 || parent.order != nil else {
                parent.viewerLink.placeId = nil
                return
            }
            let middle = CGPoint(x: collectionView.bounds.midX,
                                 y: collectionView.contentOffset.y + inset.top + (collectionView.bounds.height - inset.top - inset.bottom) / 2)
            guard let indexPath = collectionView.indexPathForItem(at: middle) ?? collectionView.indexPathsForVisibleItems.max(),
                  let index = itemIndex(row: indexPath.item) else { return }
            parent.viewerLink.placeId = parent.model.items[index].assetId
        }

        /// Grid → List: the grid's middle photo in the middle of the list.
        /// False while the list has no height or rows yet: asked again.
        private func place(_ assetId: String) -> Bool {
            guard let collectionView, collectionView.window != nil else { return false }
            collectionView.layoutIfNeeded()
            guard collectionView.bounds.height > 0, rowCount > 0, rowCount == parent?.model.items.count else { return false }
            guard let row = row(of: assetId), row < rowCount else { return true }
            scroll(toRow: row, at: .centeredVertically)
            collectionView.layoutIfNeeded()
            return true
        }
    }
}

/// The keys the list answers, asked of its coordinator.
@MainActor
private protocol LibraryListKeyHandler: AnyObject {
    func action(for key: LibraryListKey) -> LibraryListKeyAction
    func perform(_ key: LibraryListKey)
}

/// The list's collection view stands in the responder chain in the frame:
/// its key commands are the list's keys (no UIKit focus, which walked every
/// visible cell), and the ⌘/⇧ presses it hears tell a modified click from a
/// plain one when the touch carries no flags.
private final class LibraryListCollectionView: UICollectionView {
    weak var keyHandler: LibraryListKeyHandler?
    var tracksKeys = false {
        didSet {
            guard tracksKeys != oldValue else { return }
            if !tracksKeys {
                heldModifiers = []
                if isFirstResponder { resignFirstResponder() }
            } else {
                claimKeysIfFree()
            }
        }
    }
    private(set) var heldModifiers: UIKeyModifierFlags = []

    override var canBecomeFirstResponder: Bool { tracksKeys && window != nil && !isCoveredBySheet }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { heldModifiers = [] } else { claimKeysIfFree() }
        // An app going inactive loses the key-up (⌘-Tab away): ⌘ must not
        // stay held and turn every later click into a ⌘-click (the grid's rule).
        if window != nil, resignObserver == nil {
            resignObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.heldModifiers = [] }
            }
        }
    }

    private var resignObserver: NSObjectProtocol?

    deinit {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    /// After this update, when nothing else holds the keys: a list swapped
    /// in under a focused search field must not take its typing.
    func claimKeysIfFree() {
        Task { @MainActor [weak self] in
            guard let self, self.tracksKeys, self.window != nil, !self.isFirstResponder, !self.isCoveredBySheet,
                  UIResponder.currentFirstResponder == nil else { return }
            self.becomeFirstResponder()
        }
    }

    /// A touch landed on the list: back in the chain if a field took it.
    func claimKeysIfNeeded() {
        guard tracksKeys, window != nil, !isFirstResponder else { return }
        becomeFirstResponder()
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        heldModifiers = []
        return super.resignFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        guard tracksKeys else { return nil }
        return Self.bindings.map { input, flags, key in
            let command = UIKeyCommand(input: input, modifierFlags: flags, action: #selector(runKey(_:)))
            // Over a text view's own arrows and Space (none here while the
            // list holds the keys, but the system's scroll keys would win).
            command.wantsPriorityOverSystemBehavior = true
            // No title: Select All / Deselect All are not menu-bar rows yet
            // (`CommandCatalog`: pending), so the ⌘-hold list stays as it is.
            return command
        }
    }

    /// ↑ ↓ Return Space Esc are the list's; ⌘A and ⇧⌘A the catalog's keys.
    private static let bindings: [(String, UIKeyModifierFlags, LibraryListKey)] = {
        var rows: [(String, UIKeyModifierFlags, LibraryListKey)] = [
            (UIKeyCommand.inputUpArrow, [], .up),
            (UIKeyCommand.inputDownArrow, [], .down),
            ("\r", [], .open),
            (" ", [], .toggle),
        ]
        for key in LibraryListKey.allCases {
            guard let command = key.command?.key, case .character(let character) = command.input else { continue }
            var flags: UIKeyModifierFlags = []
            if command.modifiers.contains(.command) { flags.insert(.command) }
            if command.modifiers.contains(.shift) { flags.insert(.shift) }
            rows.append((String(character), flags, key))
        }
        return rows
    }()

    @objc private func runKey(_ command: UIKeyCommand) {
        guard let key = key(for: command) else { return }
        keyHandler?.perform(key)
    }

    private func key(for command: UIKeyCommand) -> LibraryListKey? {
        let flags = command.modifierFlags.intersection([.command, .shift, .alternate, .control])
        return Self.bindings.first { $0.0 == command.input && $0.1 == flags }?.2
    }

    /// A key that would do nothing (Return with no cursor) is not taken:
    /// it goes on up the chain, to the screen's own keys.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(runKey(_:)) {
            // A sheet over the window (Go to Date, Export, Settings) leaves the
            // list in it: its Return and Esc are the sheet's.
            guard !isCoveredBySheet else { return false }
            guard let command = sender as? UIKeyCommand, let key = key(for: command) else { return false }
            return keyHandler?.action(for: key) != LibraryListKeyAction.none
        }
        return super.canPerformAction(action, withSender: sender)
    }

    private static func bareKey(_ press: UIPress) -> LibraryListKey? {
        guard let key = press.key, key.modifierFlags.intersection([.command, .shift, .alternate, .control]).isEmpty else { return nil }
        switch key.keyCode {
        case .keyboardEscape: return .escape
        case .keyboardReturnOrEnter, .keypadEnter: return .open
        default: return nil
        }
    }

    private var isCoveredBySheet: Bool {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let controller = next as? UIViewController, controller.presentedViewController != nil { return true }
            responder = next
        }
        return false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        track(presses, isDown: true)
        // Esc and Return did not reach their key commands in a driven run
        // (iPadOS 26.5; ↑ ↓ Space ⌘A did): read off the press as well, when
        // it has work to do. A matched key command never gets here.
        if tracksKeys, !isCoveredBySheet,
           let press = presses.first(where: { Self.bareKey($0) != nil }),
           let key = Self.bareKey(press),
           keyHandler?.action(for: key) != LibraryListKeyAction.none {
            keyHandler?.perform(key)
            handledPresses.insert(ObjectIdentifier(press))
            let rest = presses.subtracting([press])
            if !rest.isEmpty { super.pressesBegan(rest, with: event) }
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        track(presses, isDown: false)
        let rest = unhandled(presses)
        if !rest.isEmpty { super.pressesEnded(rest, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        track(presses, isDown: false)
        let rest = unhandled(presses)
        if !rest.isEmpty { super.pressesCancelled(rest, with: event) }
    }

    /// Presses this list took in `pressesBegan`: their end is not passed on
    /// either, so nothing above sees an end with no begin.
    private var handledPresses: Set<ObjectIdentifier> = []

    private func unhandled(_ presses: Set<UIPress>) -> Set<UIPress> {
        presses.filter { handledPresses.remove(ObjectIdentifier($0)) == nil }
    }

    private func track(_ presses: Set<UIPress>, isDown: Bool) {
        for press in presses {
            let flag: UIKeyModifierFlags
            switch press.key?.keyCode {
            case .keyboardLeftGUI?, .keyboardRightGUI?: flag = .command
            case .keyboardLeftShift?, .keyboardRightShift?: flag = .shift
            default: continue
            }
            if isDown { heldModifiers.insert(flag) } else { heldModifiers.remove(flag) }
        }
    }
}

/// One row: tick, thumbnail, then a label per column at the layout's x —
/// or, compact, the file name over the date and exposure, stars on the right.
private final class LibraryListCell: UICollectionViewCell {
    static let reuseIdentifier = "LibraryListCell"

    let thumbnailView = UIImageView()
    private let tickView = UIImageView()
    private var labels: [LibraryListColumn: UILabel] = [:]
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let starsLabel = UILabel()
    private let separator = UIView()
    private var requestId: PHImageRequestID?
    private var requestedId: String?
    /// What the row shows, to draw it again when its picture changes.
    private var shown: (item: LibraryGridItem, asset: PHAsset?)?
    private var requestedSide: Double = 0
    /// A folder, drive or server photo's cached preview being decoded.
    private var fileThumbnailTask: Task<Void, Never>?
    private weak var photoLibrary: PhotoLibraryService?
    private var layout: LibraryListLayout?
    private var isRowSelected = false
    private var isCursor = false
    private var isHovered = false
    /// Set by the table on every configure; a cell has no environment.
    var theme: Theme = .darkroom {
        didSet { if theme.id != oldValue.id { applyTheme() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        thumbnailView.contentMode = .scaleAspectFill
        thumbnailView.clipsToBounds = true
        thumbnailView.layer.cornerRadius = 4
        thumbnailView.layer.cornerCurve = .continuous
        contentView.addSubview(thumbnailView)
        NotificationCenter.default.addObserver(self, selector: #selector(pictureChanged), name: .photoPictureChanged, object: nil)
        tickView.contentMode = .center
        contentView.addSubview(tickView)
        for column in LibraryListColumn.touchColumns {
            let label = UILabel()
            // Numbers are readouts (DESIGN.md §2a): ISO, aperture, sizes
            // and dates line up column to column.
            // Footnote, not subheadline: mono is wider, and "9/28/26 6:42 PM"
            // must fit Date's 134pt, "1/1000 s" Shutter's 80pt.
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingTail
            label.textAlignment = column.isNumeric || column == .rating ? .right : .natural
            contentView.addSubview(label)
            labels[column] = label
        }
        labels[.rating]?.textAlignment = .left
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        detailLabel.adjustsFontForContentSizeCategory = true
        starsLabel.adjustsFontForContentSizeCategory = true
        for view in [titleLabel, detailLabel, starsLabel] { contentView.addSubview(view) }
        contentView.addSubview(separator)
        applyTheme()
        isAccessibilityElement = true
        selectedBackgroundView = nil
        // Hover with a pointer (FS-21.01 §8): the row fills flat, as the
        // Mac's table does — no lifted highlight over a 1000pt row.
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))))
        contentView.layer.cornerCurve = .continuous
        // The outline is a CGColor: it does not follow light ↔ dark by itself.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: LibraryListCell, _: UITraitCollection) in
            if cell.isCursor { cell.updateBackground() }
        }
    }

    /// The readout faces, text colours and the rule: everything here a
    /// theme decides.
    private func applyTheme() {
        for column in LibraryListColumn.touchColumns {
            if column.isNumeric || column == .date { labels[column]?.font = theme.uiLabel(.footnote) }
            labels[column]?.textColor = theme.uiColor(column == .name ? theme.textPrimary : theme.textSecondary)
        }
        thumbnailView.backgroundColor = theme.uiColor(theme.fill)
        titleLabel.textColor = theme.uiColor(theme.textPrimary)
        detailLabel.font = theme.uiLabel(.footnote)
        detailLabel.textColor = theme.uiColor(theme.textSecondary)
        separator.backgroundColor = theme.uiColor(theme.hairline)
        setNeedsLayout()
    }

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        let hovered = recognizer.state == .began || recognizer.state == .changed
        guard hovered != isHovered else { return }
        isHovered = hovered
        updateBackground()
    }

    /// DESIGN.md §10 `fill`: a flat control fill (black 5 % / white 7 %),
    /// for a hovered row and a pressed one alike.
    private static let hoverFill = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.07) : UIColor(white: 0, alpha: 0.05)
    }

    /// The Mac table's `accentSoft` (14 % accent light, 18 % dark), the
    /// board `IP_LibraryList` picked row.
    private static let pickedFill = UIColor { traits in
        AppAccent.uiColor.resolvedColor(with: traits).withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.18 : 0.14)
    }

    /// Picked rows in the Mac's `accentSoft` (14 % accent), as the
    /// sidebar's drop target (DESIGN §10.2 exception); a hovered or pressed
    /// row fills flat; the keyboard's row has a 2pt full-accent outline
    /// (≥ 3:1 over a picked row's tint), over whichever fill it has.
    private func updateBackground() {
        let fill: UIColor = if isRowSelected {
            Self.pickedFill
        } else if isHighlighted || isHovered {
            Self.hoverFill
        } else {
            .clear
        }
        contentView.backgroundColor = fill
        contentView.layer.borderWidth = isCursor ? 2 : 0
        contentView.layer.cornerRadius = isCursor ? 6 : 0
        // Full accent: the only sign of where Return and Space act, over a
        // picked row's tint too (≥ 3:1).
        contentView.layer.borderColor = isCursor ? AppAccent.uiColor.resolvedColor(with: traitCollection).cgColor : nil
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        clear()
    }

    /// No photo (an order not yet for these rows): nothing of the last one shows.
    func clear() {
        if let requestId { photoLibrary?.cancelThumbnailRequest(requestId) }
        requestId = nil
        requestedId = nil
        shown = nil
        fileThumbnailTask?.cancel()
        fileThumbnailTask = nil
        thumbnailView.image = nil
        for label in labels.values { label.text = nil }
        titleLabel.text = nil
        detailLabel.text = nil
        starsLabel.attributedText = nil
        accessibilityLabel = nil
        isCursor = false
        isHovered = false
        updateBackground()
    }

    func configure(item: LibraryGridItem, details: LibraryTableQueries.Details?, layout: LibraryListLayout,
                   isSelecting: Bool, isSelected: Bool, isCursor: Bool, asset: PHAsset?, photoLibrary: PhotoLibraryService) {
        self.photoLibrary = photoLibrary
        self.layout = layout
        isRowSelected = isSelected
        self.isCursor = isCursor
        let compact = layout.isCompact
        let shown = Set(layout.cells.map(\.column))
        for (column, label) in labels {
            label.isHidden = compact || !shown.contains(column)
            label.text = column.text(for: item, details: details)
        }
        labels[.rating]?.attributedText = stars(details?.rating ?? 0, font: Self.starFont)
        titleLabel.isHidden = !compact
        detailLabel.isHidden = !compact
        starsLabel.isHidden = !compact
        if compact {
            titleLabel.text = LibraryListColumn.name.text(for: item, details: details)
            detailLabel.text = ([LibraryListColumn.date, .camera, .focal, .aperture, .shutter]
                .map { $0.text(for: item, details: details) } + [item.iso.map { "ISO \($0)" } ?? ""])
                .filter { !$0.isEmpty }.joined(separator: " · ")
            starsLabel.attributedText = (details?.rating ?? 0) > 0 ? stars(details?.rating ?? 0, font: Self.starFont) : nil
        }
        tickView.isHidden = !isSelecting
        // The grid tile's tick (filled accent circle), sized with the text.
        tickView.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle",
                                 withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3))
        tickView.tintColor = theme.uiColor(isSelected ? theme.accent : theme.textTertiary)
        updateBackground()
        // The name is the row; the rest is its value (VoiceOver reads it after).
        accessibilityLabel = LibraryListColumn.name.text(for: item, details: details)
        let rating = details?.rating ?? 0
        accessibilityValue = ([MediaKind(storedValue: item.mediaType) == .video
                                ? String(localized: "Video", comment: "VoiceOver: a list row that is a video") : nil]
            + [LibraryListColumn.date, .camera, .lens, .focal, .aperture, .shutter].map { $0.text(for: item, details: details) }
            + [item.iso.map { "ISO \($0)" },
               rating > 0 ? String(localized: "^[\(rating) star](inflect: true)", comment: "VoiceOver: a list row's rating") : nil])
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityTraits = isSelecting ? (isSelected ? [.button, .selected] : .button) : .button
        setNeedsLayout()
        loadThumbnail(item: item, asset: asset, photoLibrary: photoLibrary)
    }

    /// Same photo, new picture (Rotate, Revert to Original).
    @objc private func pictureChanged(_ note: Notification) {
        guard let shown, let photoLibrary, note.object as? String == shown.item.assetId else { return }
        requestedId = nil
        loadThumbnail(item: shown.item, asset: shown.asset, photoLibrary: photoLibrary)
    }

    private func loadThumbnail(item: LibraryGridItem, asset: PHAsset?, photoLibrary: PhotoLibraryService) {
        shown = (item, asset)
        guard let asset else {
            // A photo only in a folder, on a drive or a server: its cached
            // preview, decoded off the main thread once per row.
            let id = "file:" + item.assetId
            guard requestedId != id else { return }
            if let requestId { photoLibrary.cancelThumbnailRequest(requestId) }
            requestId = nil
            fileThumbnailTask?.cancel()
            requestedId = id
            thumbnailView.image = nil
            let index = photoLibrary.fileThumbnails, photoId = item.assetId
            if index.photosCopyId(of: photoId) != nil {
                // Also in Photos: that copy has the edit the file lacks (FS-05.05 AC-98).
                let side = LibraryListLayout.thumbnailSide * Double(traitCollection.displayScale)
                fileThumbnailTask = Task { [weak self] in
                    guard let copy = await photoLibrary.photosCopyForTile(of: photoId),
                          let self, !Task.isCancelled, self.requestedId == id else { return }
                    self.requestId = photoLibrary.requestThumbnail(
                        for: copy, targetSize: CGSize(width: side, height: side), resizeMode: .fast, allowNetwork: false
                    ) { [weak self] image, delivery in
                        guard let self, self.requestedId == id else { return }
                        if let image { self.thumbnailView.image = photoLibrary.turned(image, of: photoId) }
                        if delivery.isFinal { self.requestId = nil }
                    }
                }
                return
            }
            guard index.hasThumbnail(for: photoId) else { return }
            fileThumbnailTask = Task { [weak self] in
                let image = await Task.detached(priority: .userInitiated) { index.image(for: photoId) }.value
                guard let self, !Task.isCancelled, self.requestedId == id else { return }
                self.thumbnailView.image = image.map { photoLibrary.turned($0, of: photoId) }
            }
            return
        }
        // Same photo, same size (a resize can switch 32 ↔ 44pt rows): nothing to ask.
        let side = (layout?.isCompact == true ? LibraryListLayout.compactThumbnailSide : LibraryListLayout.thumbnailSide)
            * Double(traitCollection.displayScale)
        guard asset.localIdentifier != requestedId || side != requestedSide else { return }
        requestedSide = side
        if let requestId { photoLibrary.cancelThumbnailRequest(requestId) }
        fileThumbnailTask?.cancel()
        fileThumbnailTask = nil
        if requestedId != asset.localIdentifier { thumbnailView.image = nil }
        requestedId = asset.localIdentifier
        requestId = photoLibrary.requestThumbnail(
            for: asset, targetSize: CGSize(width: side, height: side), resizeMode: .fast, allowNetwork: false
        ) { [weak self] image, delivery in
            guard let self, self.requestedId == asset.localIdentifier else { return }
            if let image { self.thumbnailView.image = image }
            if delivery.isFinal { self.requestId = nil }
        }
    }

    /// The board's stars: 13pt each, five in the 74pt Rating column.
    private static var starFont: UIFont { UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 12)) }

    /// Filled stars in the label's colour, the rest faint (board: ★★★★ + ★).
    private func stars(_ rating: Int, font: UIFont?) -> NSAttributedString {
        let rating = max(0, min(5, rating))
        let text = NSMutableAttributedString(string: String(repeating: "★", count: rating),
                                             attributes: [.foregroundColor: theme.uiColor(theme.textPrimary), .font: font as Any])
        // design-lint: allow system-color — an unset star is fainter than any text role
        let faint = UIColor.quaternaryLabel
        text.append(NSAttributedString(string: String(repeating: "★", count: 5 - rating),
                                       attributes: [.foregroundColor: faint, .font: font as Any]))
        return text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let layout else { return }
        let height = bounds.height
        separator.frame = CGRect(x: layout.tickWidth + (layout.isCompact ? AppTheme.Size.screenMargin : 0),
                                 y: height - theme.hairlineWidth, width: bounds.width, height: theme.hairlineWidth)
        if layout.tickWidth > 0 {
            tickView.frame = CGRect(x: layout.isCompact ? AppTheme.Size.screenMargin - 4 : 0, y: 0,
                                    width: layout.tickWidth, height: height)
        }
        if layout.isCompact {
            let side = LibraryListLayout.compactThumbnailSide
            let leading = AppTheme.Size.screenMargin + (layout.tickWidth > 0 ? layout.tickWidth : 0)
            thumbnailView.frame = CGRect(x: leading, y: (height - side) / 2, width: side, height: side)
            let textX = leading + side + LibraryListLayout.thumbnailGap
            let starsWidth = starsLabel.attributedText == nil ? 0 : starsLabel.intrinsicContentSize.width
            starsLabel.frame = CGRect(x: bounds.width - AppTheme.Size.screenMargin - starsWidth, y: 0, width: starsWidth, height: height / 2)
            let textWidth = bounds.width - textX - AppTheme.Size.screenMargin - (starsWidth > 0 ? starsWidth + 8 : 0)
            let titleHeight = ceil(titleLabel.font.lineHeight), detailHeight = ceil(detailLabel.font.lineHeight)
            let top = (height - titleHeight - detailHeight - 2) / 2
            titleLabel.frame = CGRect(x: textX, y: top, width: textWidth, height: titleHeight)
            detailLabel.frame = CGRect(x: textX, y: top + titleHeight + 2, width: bounds.width - textX - AppTheme.Size.screenMargin, height: detailHeight)
            return
        }
        let inset = AppTheme.Spacing.xs
        for cell in layout.cells {
            guard let label = labels[cell.column] else { continue }
            if cell.column == .name {
                let side = LibraryListLayout.thumbnailSide
                thumbnailView.frame = CGRect(x: cell.x, y: (height - side) / 2, width: side, height: side)
                let textX = cell.x + side + LibraryListLayout.thumbnailGap
                label.frame = CGRect(x: textX, y: 0, width: cell.x + cell.width - textX - inset, height: height)
            } else {
                label.frame = CGRect(x: cell.x + inset, y: 0, width: cell.width - inset * 2, height: height)
            }
        }
    }

    override var isHighlighted: Bool {
        didSet { updateBackground() }
    }
}
#endif
