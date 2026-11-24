#if os(iOS)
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
    let onOpen: (String) -> Void
    let onToggle: (String) -> Void
    let contextMenu: (String) -> UIMenu?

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
                onOpen: onOpen,
                onToggle: onToggle,
                contextMenu: contextMenu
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
        .overlay(alignment: .bottom) { Divider() }
    }

    private var sortLine: String {
        guard let shownSort else { return model.appliedSort.displayName }
        return String(localized: "Sorted by \(shownSort.column.title)", comment: "Phone Library list: the sort menu's label, e.g. Sorted by Date")
    }
}

/// The column header (board `IP_LibraryList`: 36pt, 13 semibold secondary,
/// the sorted column in primary with a chevron). Every title is a button.
private struct LibraryListHeader: View {
    let layout: LibraryListLayout
    let sort: LibraryListSort?
    let isEnabled: (LibraryListColumn) -> Bool
    let onTap: (LibraryListColumn) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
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
        .overlay(alignment: .bottom) { Divider() }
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
    let onOpen: (String) -> Void
    let onToggle: (String) -> Void
    let contextMenu: (String) -> UIMenu?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let flow = UICollectionViewFlowLayout()
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        let view = UICollectionView(frame: .zero, collectionViewLayout: flow)
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.contentInsetAdjustmentBehavior = .always
        // As the grid: with a keyboard attached, UIKit's focus walk over the
        // visible cells took most of the main thread (trace 2026-11-14).
        view.allowsFocus = false
        view.register(LibraryListCell.self, forCellWithReuseIdentifier: LibraryListCell.reuseIdentifier)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        context.coordinator.collectionView = view
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        view.contentInset.bottom = bottomInset
        view.verticalScrollIndicatorInsets.bottom = bottomInset
        // Every update, as the grid does: whichever of the two was built last
        // holds the link and the asset signal; closures of a list that is gone
        // hold it weakly and answer nothing.
        coordinator.register(link: viewerLink, signal: model.assetLoadSignal)
        coordinator.apply(self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var parent: LibraryListTable?
        weak var collectionView: UICollectionView?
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
            link.revealer = { [weak self] id in self?.reveal(id, at: .centeredVertically) }
            link.jumper = { [weak self] id in self?.reveal(id, at: .top) }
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
                collectionView.scrollToItem(at: indexPath, at: position, animated: false)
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
                asset: parent.model.asset(atFlatIndex: index),
                photoLibrary: parent.photoLibrary
            )
        }

        // MARK: Taps and the menu

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            guard let parent, let index = itemIndex(row: indexPath.item) else { return }
            let id = parent.model.items[index].assetId
            if parent.isSelecting { parent.onToggle(id) } else { parent.onOpen(id) }
        }

        func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                            point: CGPoint) -> UIContextMenuConfiguration? {
            guard let parent, !parent.isSelecting, indexPaths.count == 1,
                  let index = itemIndex(row: indexPaths[0].item) else { return nil }
            let id = parent.model.items[index].assetId
            return UIContextMenuConfiguration(identifier: id as NSString, previewProvider: nil) { _ in
                parent.contextMenu(id)
            }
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
    private var requestedSide: Double = 0
    /// A folder, drive or server photo's cached preview being decoded.
    private var fileThumbnailTask: Task<Void, Never>?
    private weak var photoLibrary: PhotoLibraryService?
    private var layout: LibraryListLayout?
    private var isRowSelected = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        thumbnailView.contentMode = .scaleAspectFill
        thumbnailView.clipsToBounds = true
        thumbnailView.layer.cornerRadius = 4
        thumbnailView.layer.cornerCurve = .continuous
        thumbnailView.backgroundColor = .tertiarySystemFill
        contentView.addSubview(thumbnailView)
        tickView.contentMode = .center
        contentView.addSubview(tickView)
        for column in LibraryListColumn.touchColumns {
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingTail
            label.textAlignment = column.isNumeric || column == .rating ? .right : .natural
            label.textColor = column == .name ? .label : .secondaryLabel
            contentView.addSubview(label)
            labels[column] = label
        }
        labels[.rating]?.textAlignment = .left
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        detailLabel.font = .preferredFont(forTextStyle: .footnote)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        starsLabel.adjustsFontForContentSizeCategory = true
        for view in [titleLabel, detailLabel, starsLabel] { contentView.addSubview(view) }
        separator.backgroundColor = .separator
        contentView.addSubview(separator)
        isAccessibilityElement = true
        selectedBackgroundView = nil
        // Hover with a pointer (FS-21.01 §8): a highlight, nothing more.
        addInteraction(UIPointerInteraction(delegate: nil))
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
        fileThumbnailTask?.cancel()
        fileThumbnailTask = nil
        thumbnailView.image = nil
        for label in labels.values { label.text = nil }
        titleLabel.text = nil
        detailLabel.text = nil
        starsLabel.attributedText = nil
        accessibilityLabel = nil
    }

    func configure(item: LibraryGridItem, details: LibraryTableQueries.Details?, layout: LibraryListLayout,
                   isSelecting: Bool, isSelected: Bool, asset: PHAsset?, photoLibrary: PhotoLibraryService) {
        self.photoLibrary = photoLibrary
        self.layout = layout
        isRowSelected = isSelected
        let compact = layout.isCompact
        let shown = Set(layout.cells.map(\.column))
        for (column, label) in labels {
            label.isHidden = compact || !shown.contains(column)
            label.text = column.text(for: item, details: details)
        }
        labels[.rating]?.attributedText = Self.stars(details?.rating ?? 0, font: Self.starFont)
        titleLabel.isHidden = !compact
        detailLabel.isHidden = !compact
        starsLabel.isHidden = !compact
        if compact {
            titleLabel.text = LibraryListColumn.name.text(for: item, details: details)
            detailLabel.text = ([LibraryListColumn.date, .camera, .focal, .aperture, .shutter]
                .map { $0.text(for: item, details: details) } + [item.iso.map { "ISO \($0)" } ?? ""])
                .filter { !$0.isEmpty }.joined(separator: " · ")
            starsLabel.attributedText = (details?.rating ?? 0) > 0 ? Self.stars(details?.rating ?? 0, font: Self.starFont) : nil
        }
        tickView.isHidden = !isSelecting
        // The grid tile's tick (filled accent circle), sized with the text.
        tickView.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle",
                                 withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3))
        tickView.tintColor = isSelected ? AppAccent.uiColor : .secondaryLabel
        // Board `IP_LibraryList`: picked rows in the Mac's `accentSoft` (14 %
        // accent), as the sidebar's drop target (DESIGN §10.2 exception).
        contentView.backgroundColor = isSelected ? AppAccent.uiColor.withAlphaComponent(0.14) : .clear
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

    private func loadThumbnail(item: LibraryGridItem, asset: PHAsset?, photoLibrary: PhotoLibraryService) {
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
            guard photoLibrary.fileThumbnails.hasThumbnail(for: item.assetId) else { return }
            let index = photoLibrary.fileThumbnails, photoId = item.assetId
            fileThumbnailTask = Task { [weak self] in
                let image = await Task.detached(priority: .userInitiated) { index.image(for: photoId) }.value
                guard let self, !Task.isCancelled, self.requestedId == id else { return }
                self.thumbnailView.image = image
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
    private static func stars(_ rating: Int, font: UIFont?) -> NSAttributedString {
        let rating = max(0, min(5, rating))
        let text = NSMutableAttributedString(string: String(repeating: "★", count: rating),
                                             attributes: [.foregroundColor: UIColor.label, .font: font as Any])
        text.append(NSAttributedString(string: String(repeating: "★", count: 5 - rating),
                                       attributes: [.foregroundColor: UIColor.quaternaryLabel, .font: font as Any]))
        return text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let layout else { return }
        let height = bounds.height
        let scale = traitCollection.displayScale
        separator.frame = CGRect(x: layout.tickWidth + (layout.isCompact ? AppTheme.Size.screenMargin : 0),
                                 y: height - 1 / scale, width: bounds.width, height: 1 / scale)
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
        didSet {
            guard !isRowSelected else { return }
            contentView.backgroundColor = isHighlighted ? .systemFill : .clear
        }
    }
}
#endif
