import Foundation

/// The Library as a table — the Mac's list view (FS-18.02 §3, board
/// `MAC_LibraryList`) and the iPad and iPhone List mode (FS-21.02 §1, board
/// `IP_LibraryList`; FS-21.01b §5): one set of columns, one sort, one set of
/// words. The Mac draws every column; the iPad and the phone the board's nine.
enum LibraryListColumn: String, CaseIterable, Sendable {
    case name, date, camera, lens, focal, aperture, shutter, iso, rating, source, size

    /// The iPad and iPhone table, in the board's order (`IP_LibraryList`).
    static let touchColumns: [LibraryListColumn] = [.name, .date, .camera, .lens, .focal, .aperture, .shutter, .iso, .rating]

    var title: String {
        switch self {
        case .name: String(localized: "Name", comment: "Mac list view column")
        case .date: String(localized: "Date", comment: "Mac list view column")
        case .camera: String(localized: "Camera", comment: "Mac list view column")
        case .lens: String(localized: "Lens", comment: "Mac list view column")
        case .focal: String(localized: "Focal", comment: "Mac list view column")
        case .aperture: String(localized: "Aperture", comment: "Mac list view column")
        case .shutter: String(localized: "Shutter", comment: "Mac list view column")
        case .iso: String(localized: "ISO", comment: "Mac list view column")
        case .rating: String(localized: "Rating", comment: "Mac list view column")
        case .source: String(localized: "Source", comment: "Mac list view column")
        case .size: String(localized: "Size", comment: "Mac list view column")
        }
    }

    /// Right-aligned, as numbers are (Focal, Aperture, Shutter, ISO, Size).
    var isNumeric: Bool { [.focal, .aperture, .shutter, .iso, .size].contains(self) }

    /// A first tap on Date, ISO, Focal, Rating or Size shows the largest
    /// first, as Finder does for dates and sizes; the others start at A.
    var ascendsFirst: Bool { ![.date, .iso, .focal, .rating, .size].contains(self) }

    /// The library's own order for this column, when the library can sort by
    /// it (in SQL, so the grid follows): Date, Focal, Aperture, Shutter, ISO,
    /// Size. Nil for the columns sorted here (Name, Camera, Lens, Rating, Source).
    func sortOption(ascending: Bool) -> SortOption? {
        switch self {
        case .date: ascending ? .dateTakenOldest : .dateTakenNewest
        case .focal: ascending ? .focalLengthAscending : .focalLengthDescending
        case .aperture: ascending ? .apertureAscending : .apertureDescending
        case .shutter: ascending ? .shutterSpeedFastest : .shutterSpeedSlowest
        case .iso: ascending ? .isoAscending : .isoDescending
        case .size: ascending ? .fileSizeSmallest : .fileSizeLargest
        default: nil
        }
    }

    /// The column a library order belongs to, and which way it runs.
    static func column(for sort: SortOption) -> (column: LibraryListColumn, ascending: Bool)? {
        for column in allCases {
            if column.sortOption(ascending: true) == sort { return (column, true) }
            if column.sortOption(ascending: false) == sort { return (column, false) }
        }
        return nil
    }

    /// A cell's words. Rating is "★★★★·" (stars, then dots to five).
    func text(for item: LibraryGridItem, details: LibraryTableQueries.Details?) -> String {
        switch self {
        case .name: item.originalFilename ?? ""
        case .date: item.creationDateValue.map { Self.dateFormatter.string(from: $0) } ?? ""
        case .camera: details?.camera ?? ""
        case .lens: details?.lens ?? ""
        case .focal: item.focalLength.flatMap { Self.oneDecimal.string(from: NSNumber(value: $0)) }.map { "\($0) mm" } ?? ""
        case .aperture: item.aperture.flatMap { Self.twoDecimals.string(from: NSNumber(value: $0)) }.map { "f/\($0)" } ?? ""
        // The index stores "1/250s" or "1/250": one unit, spaced as the board.
        case .shutter: item.shutterSpeedDisplay.map { Self.shutterText($0) } ?? ""
        // No grouping: "ISO 12800" is read as one number, not 12,800.
        case .iso: item.iso.map(String.init) ?? ""
        case .rating: details.map { ListStarText.text($0.rating) } ?? ""
        case .source: details?.sourceName ?? ""
        case .size: item.fileSize.map { Self.bytes.string(fromByteCount: Int64($0)) } ?? ""
        }
    }

    static func shutterText(_ display: String) -> String {
        let bare = display.hasSuffix("s") ? String(display.dropLast()).trimmingCharacters(in: .whitespaces) : display
        return "\(bare) s"
    }

    // One formatter each, made once: a cell is configured on every scroll
    // and every sort, and a formatter per cell was most of a sort's cost.
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        // Two-digit year, as the board ("9/28/26 6:42 PM"): the short style
        // spells four in some regions and ran out of the 134pt column.
        formatter.setLocalizedDateFormatFromTemplate("yyMd jmm")
        return formatter
    }()
    private static let oneDecimal: NumberFormatter = decimals(1)
    private static let twoDecimals: NumberFormatter = decimals(2)
    private static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static func decimals(_ digits: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = digits
        formatter.minimumFractionDigits = 0
        return formatter
    }
}

/// "★★★★·" — filled stars then dots to five, as the boards draw them.
enum ListStarText {
    static func text(_ stars: Int) -> String {
        let stars = max(0, min(5, stars))
        return String(repeating: "★", count: stars) + String(repeating: "·", count: 5 - stars)
    }
}

/// The table's order: the library's own (Date, Focal, Aperture, Shutter, ISO,
/// Size — sorted in SQL, the grid follows) or one sorted here over the rows
/// already read (Name, Camera, Lens, Rating, Source). A header tap picks a
/// column; a second tap on it turns the order round.
struct LibraryListSort: Hashable, Sendable {
    var column: LibraryListColumn
    var ascending: Bool

    /// The table's order while the library sorts by `sort` and no local
    /// order is on.
    static func following(_ sort: SortOption) -> LibraryListSort? {
        LibraryListColumn.column(for: sort).map { LibraryListSort(column: $0.column, ascending: $0.ascending) }
    }

    /// What a tap on `column`'s header leads to, from the order shown now.
    static func tapping(_ column: LibraryListColumn, current: LibraryListSort?) -> LibraryListSort {
        if let current, current.column == column {
            return LibraryListSort(column: column, ascending: !current.ascending)
        }
        return LibraryListSort(column: column, ascending: column.ascendsFirst)
    }

    /// The library's order this sort sets, or nil when it is sorted here.
    var libraryOrder: SortOption? { column.sortOption(ascending: ascending) }

    /// Kept in the defaults with the library order it was made over
    /// ("name|ascending|dateTakenNewest"): a Sort By chosen since — in the
    /// grid, on another device class — ends it, so table and grid agree.
    func storageValue(over librarySort: SortOption) -> String {
        "\(column.rawValue)|\(ascending ? "ascending" : "descending")|\(librarySort.rawValue)"
    }

    /// A stored local sort, while the library is still in the order it was
    /// made over; nil for anything else (a library column, another order).
    static func restored(_ stored: String, librarySort: SortOption) -> LibraryListSort? {
        let parts = stored.split(separator: "|").map(String.init)
        guard parts.count == 3, parts[2] == librarySort.rawValue, let column = LibraryListColumn(rawValue: parts[0]),
              column.sortOption(ascending: true) == nil else { return nil }
        return LibraryListSort(column: column, ascending: parts[1] == "ascending")
    }

    /// The table's rows in order: the library's rows (bottom-anchored, so
    /// the sort's first row last) turned round, then — for a column sorted
    /// here — ordered by it, ties and missing values kept in library order
    /// (missing last). Positions into `items`; keys built once (not per
    /// comparison) so 55k rows sort in milliseconds.
    static func order(_ items: [LibraryGridItem], local: LibraryListSort?,
                      details: [String: LibraryTableQueries.Details]) -> [Int] {
        let libraryOrder = Array(items.indices.reversed())
        guard let local, local.libraryOrder == nil else { return libraryOrder }
        return sortedPositions(libraryOrder.map { items[$0] }, column: local.column, ascending: local.ascending,
                               details: details).map { libraryOrder[$0] }
    }

    /// Positions in `rows` sorted by a column sorted here; any other column
    /// leaves `rows` as they are.
    static func sortedPositions(_ rows: [LibraryGridItem], column: LibraryListColumn, ascending: Bool,
                                details: [String: LibraryTableQueries.Details]) -> [Int] {
        func order<T: Comparable>(_ keys: [T?]) -> [Int] {
            rows.indices.sorted { a, b in
                switch (keys[a], keys[b]) {
                case let (x?, y?): x == y ? a < b : (ascending ? x < y : x > y)
                case (_?, nil): true
                case (nil, _?): false
                default: a < b
                }
            }
        }
        switch column {
        case .name: return order(rows.map { $0.originalFilename?.localizedLowercase })
        case .camera: return order(rows.map { details[$0.assetId]?.camera?.localizedLowercase })
        case .lens: return order(rows.map { details[$0.assetId]?.lens?.localizedLowercase })
        case .rating: return order(rows.map { details[$0.assetId]?.rating })
        case .source: return order(rows.map { details[$0.assetId]?.sourceName?.localizedLowercase })
        default: return Array(rows.indices)
        }
    }
}

/// Grid or List (FS-21.02 §1; FS-21.01b §5): the Library's way of showing
/// its photos, kept between launches. ⌘1 / ⌘2 in the menu bar, the toolbar's
/// segmented control on the iPad, the filter menu's first rows on the phone.
enum LibraryViewMode: String, CaseIterable, Sendable {
    case grid, list

    static let defaultsKey = "library.viewMode"
    /// A local sort (Name, Camera, Lens, Rating) outlives the list: a trip
    /// to the grid and back finds it again.
    static let listSortKey = "library.listSort"

    var title: String {
        switch self {
        case .grid: String(localized: "Grid", comment: "Library view mode: photos as tiles")
        case .list: String(localized: "List", comment: "Library view mode: photos as a table of rows")
        }
    }

    var systemImage: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .list: "list.bullet"
        }
    }

    var command: AppCommand {
        switch self {
        case .grid: .asGrid
        case .list: .asList
        }
    }
}

/// Where the table's columns sit at a width (board `IP_LibraryList`: 1016pt
/// content, rows 44, header 36). Name, Camera and Lens share what the fixed
/// columns leave; when that is too little, columns drop from the right
/// (Lens, Shutter, Aperture, Focal, Camera) before the names get unreadable,
/// and below `compactWidth` (a phone, Split View's third) the table turns into
/// two-line rows with a Sort menu for a header (FS-21.01b §5).
struct LibraryListLayout: Equatable, Sendable {
    struct Cell: Equatable, Sendable {
        let column: LibraryListColumn
        let x: Double
        let width: Double
    }

    /// The tick column while selecting (the board's 24pt circle in 36).
    let tickWidth: Double
    let cells: [Cell]
    /// Two-line rows, no column header (a phone-wide list).
    let isCompact: Bool

    static let rowHeight: Double = 44
    static let compactRowHeight: Double = 60
    static let headerHeight: Double = 36
    static let thumbnailSide: Double = 32
    static let compactThumbnailSide: Double = 44
    /// Thumbnail to file name (the board: 32 + 12).
    static let thumbnailGap: Double = 12
    static let tickColumnWidth: Double = 36
    static let trailingMargin: Double = 4
    /// Narrower than this, the rows go two-line.
    static let compactWidth: Double = 560

    /// Board widths of the fixed columns.
    static func fixedWidth(_ column: LibraryListColumn) -> Double? {
        switch column {
        case .date: 134
        case .focal: 72
        case .aperture: 72
        case .shutter: 80
        case .iso: 66
        case .rating: 74
        case .size: 80
        default: nil
        }
    }

    /// The flexible columns' share of the room, and the least each may take.
    static func flexibleShare(_ column: LibraryListColumn) -> (weight: Double, minimum: Double) {
        switch column {
        case .name: (168, 168)
        case .camera: (172, 120)
        case .lens: (138, 120)
        default: (100, 80)
        }
    }

    /// Dropped first when the width runs out (never Name, Date, ISO, Rating).
    /// Camera last of all: the column a photographer sorts a list by.
    static let dropOrder: [LibraryListColumn] = [.lens, .shutter, .aperture, .focal, .camera]

    /// `forcesCompact`: accessibility text sizes, where nine 44pt columns
    /// would cut every word — the two-line rows grow with the text instead.
    static func resolve(width: Double, isSelecting: Bool, forcesCompact: Bool = false,
                        columns: [LibraryListColumn] = LibraryListColumn.touchColumns) -> LibraryListLayout {
        let tick = isSelecting ? tickColumnWidth : 0
        guard width >= compactWidth, !forcesCompact else { return LibraryListLayout(tickWidth: tick, cells: [], isCompact: true) }
        let room = width - tick - trailingMargin
        var shown = columns
        func need(_ set: [LibraryListColumn]) -> Double {
            set.reduce(0) { $0 + (fixedWidth($1) ?? flexibleShare($1).minimum) }
        }
        for column in dropOrder where need(shown) > room && shown.contains(column) {
            shown.removeAll { $0 == column }
        }
        let fixed = shown.reduce(0) { $0 + (fixedWidth($1) ?? 0) }
        // Shared by weight, but never under a column's minimum: a column the
        // weights would squeeze takes its minimum and the rest share the remainder.
        var flexible = shown.filter { fixedWidth($0) == nil }
        var spare = max(0, room - fixed)
        var widths: [LibraryListColumn: Double] = [:]
        while !flexible.isEmpty {
            let weights = flexible.reduce(0) { $0 + flexibleShare($1).weight }
            guard let squeezed = flexible.first(where: { spare * flexibleShare($0).weight / weights < flexibleShare($0).minimum }) else {
                for column in flexible { widths[column] = spare * flexibleShare(column).weight / weights }
                break
            }
            widths[squeezed] = flexibleShare(squeezed).minimum
            spare = max(0, spare - flexibleShare(squeezed).minimum)
            flexible.removeAll { $0 == squeezed }
        }
        var x = tick
        let cells = shown.map { column -> Cell in
            let width = fixedWidth(column) ?? widths[column] ?? 0
            defer { x += width }
            return Cell(column: column, x: x, width: width)
        }
        return LibraryListLayout(tickWidth: tick, cells: cells, isCompact: false)
    }
}
