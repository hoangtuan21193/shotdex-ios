import Foundation

/// A closed numeric range filter. Either bound may be open-ended.
struct NumericRangeFilter: Equatable, Codable, Sendable {
    var lowerBound: Double?
    var upperBound: Double?

    init(lowerBound: Double? = nil, upperBound: Double? = nil) {
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }

    var isEmpty: Bool { lowerBound == nil && upperBound == nil }

    func contains(_ value: Double) -> Bool {
        if let lowerBound, value < lowerBound { return false }
        if let upperBound, value > upperBound { return false }
        return true
    }
}

/// Which focal length column a focal filter applies to.
enum FocalLengthMode: String, Codable, CaseIterable, Sendable {
    case actual
    case equivalent
}

/// Angle-of-view buckets defined over full-frame equivalent focal length.
enum FocalAngleBucket: String, CaseIterable, Identifiable, Sendable {
    case ultraWide = "Ultra-wide"
    case wide = "Wide"
    case standard = "Standard"
    case portrait = "Portrait / Short telephoto"
    case telephoto = "Telephoto"
    case superTelephoto = "Super telephoto"

    var id: String { rawValue }

    var range: NumericRangeFilter {
        switch self {
        case .ultraWide: NumericRangeFilter(upperBound: 19.999)
        case .wide: NumericRangeFilter(lowerBound: 20, upperBound: 34.999)
        case .standard: NumericRangeFilter(lowerBound: 35, upperBound: 69.999)
        case .portrait: NumericRangeFilter(lowerBound: 70, upperBound: 134.999)
        case .telephoto: NumericRangeFilter(lowerBound: 135, upperBound: 299.999)
        case .superTelephoto: NumericRangeFilter(lowerBound: 300)
        }
    }
}

/// Quick ISO groups from the spec.
enum ISOQuickGroup: String, CaseIterable, Identifiable, Sendable {
    case upTo100 = "≤ 100"
    case from101To400 = "101–400"
    case from401To1600 = "401–1600"
    case from1601To6400 = "1601–6400"
    case above6400 = "> 6400"

    var id: String { rawValue }

    var range: NumericRangeFilter {
        switch self {
        case .upTo100: NumericRangeFilter(upperBound: 100)
        case .from101To400: NumericRangeFilter(lowerBound: 101, upperBound: 400)
        case .from401To1600: NumericRangeFilter(lowerBound: 401, upperBound: 1600)
        case .from1601To6400: NumericRangeFilter(lowerBound: 1601, upperBound: 6400)
        case .above6400: NumericRangeFilter(lowerBound: 6401)
        }
    }
}

/// Quick shutter speed groups (values in seconds).
enum ShutterQuickGroup: String, CaseIterable, Identifiable, Sendable {
    case slowerThan1_30 = "Slower than 1/30s"
    case from1_30To1_125 = "1/30 – 1/125"
    case from1_126To1_500 = "1/126 – 1/500"
    case fasterThan1_500 = "Faster than 1/500s"

    var id: String { rawValue }

    var range: NumericRangeFilter {
        switch self {
        case .slowerThan1_30: NumericRangeFilter(lowerBound: 1.0 / 30.0)
        case .from1_30To1_125: NumericRangeFilter(lowerBound: 1.0 / 125.0, upperBound: 1.0 / 30.0)
        case .from1_126To1_500: NumericRangeFilter(lowerBound: 1.0 / 500.0, upperBound: 1.0 / 126.0)
        case .fasterThan1_500: NumericRangeFilter(upperBound: 1.0 / 500.0)
        }
    }
}

/// Quick aperture groups.
enum ApertureQuickGroup: String, CaseIterable, Identifiable, Sendable {
    case f1To2 = "f/1.0 – 2.0"
    case f2_1To4 = "f/2.1 – 4.0"
    case f4_1To8 = "f/4.1 – 8.0"
    case smallerThanF8 = "Smaller than f/8"

    var id: String { rawValue }

    var range: NumericRangeFilter {
        switch self {
        case .f1To2: NumericRangeFilter(lowerBound: 1.0, upperBound: 2.0)
        case .f2_1To4: NumericRangeFilter(lowerBound: 2.1, upperBound: 4.0)
        case .f4_1To8: NumericRangeFilter(lowerBound: 4.1, upperBound: 8.0)
        case .smallerThanF8: NumericRangeFilter(lowerBound: 8.001)
        }
    }
}

/// Combined filter state for the Library screen. All conditions are ANDed;
/// values inside a multi-select set are ORed.
struct FilterCriteria: Equatable, Codable, Sendable {
    /// Exact multi-select sets (Library filter sheet): `IN (…)` on normalized
    /// columns.
    var cameraBrands: Set<String> = []
    var cameraBodies: Set<String> = []
    var lenses: Set<String> = []
    var sensorFormats: Set<SensorFormat> = []

    /// Free-typed contains-terms (smart albums): each matches `LIKE %term%`
    /// on the normalized + raw column, terms within a field ORed. Lets an
    /// album reference a value not yet indexed (e.g. "R6") so future photos
    /// join automatically.
    var cameraBrandTerms: [String] = []
    var cameraBodyTerms: [String] = []
    var lensTerms: [String] = []

    var isoRange = NumericRangeFilter()
    var shutterRange = NumericRangeFilter()
    var apertureRange = NumericRangeFilter()
    var focalRange = NumericRangeFilter()
    var focalLengthMode: FocalLengthMode = .actual

    /// Photo / video multi-select. Empty — or holding every kind — means no
    /// constraint, so the grid keeps showing both.
    var mediaKinds: Set<MediaKind> = []

    /// Capture kinds (screenshot, Live Photo, portrait, …). Several selected
    /// means "any of these", the way the other multi-selects work.
    var mediaSubtypes: Set<PhotoMediaSubtype> = []

    var favoritesOnly = false

    /// "Original on This iPhone" in the filter menu (FS-06.10 §4): only photos
    /// the original check found with every original file on this device. A
    /// photo not yet checked matches neither way, as with the Original rule.
    var originalOnDeviceOnly = false

    /// Rating ▸ in the filter menu (FS-01.12 §7). `nil` is Any. Tested
    /// against the *current* rating — the pending row when there is one, else
    /// what Photos holds.
    var ratingFilter: RatingFilter?

    /// Picks / Rejected rows of the filter menu, Unflagged from a chip or
    /// Advanced Filter. Several on means any of them; all three constrain
    /// nothing.
    var flags: Set<PhotoFlagFilter> = []

    /// "In month": the capture date falls in this calendar month, local time
    /// (FS-01.05 §4). Set by Insights' busiest-month sentence.
    var captureMonth: CaptureMonth?

    /// One clock hour of the capture time, 0–23, local time (FS-18.04 §2
    /// AC-57): what a Statistics Time of Day column opens. Not a smart-album
    /// rule yet — saving the filter as a smart album leaves it out.
    var captureHour: Int?

    /// Source ▸ in the filter menu (FS-19.04 §5): only photos with a copy in
    /// this source — there now, not hidden — the photos the Statistics Source
    /// popup counts under the same choice, so a drill opens that set. Nil is
    /// All Sources.
    var sourceId: String?

    /// Free-text search terms produced by SearchParser (camera/lens match).
    var searchText: String?

    var isEmpty: Bool {
        cameraBrands.isEmpty
            && cameraBodies.isEmpty
            && lenses.isEmpty
            && sensorFormats.isEmpty
            && cameraBrandTerms.isEmpty
            && cameraBodyTerms.isEmpty
            && lensTerms.isEmpty
            && isoRange.isEmpty
            && shutterRange.isEmpty
            && apertureRange.isEmpty
            && focalRange.isEmpty
            && mediaKinds.isEmpty
            && mediaSubtypes.isEmpty
            && !favoritesOnly
            && !originalOnDeviceOnly
            && ratingFilter == nil
            && flags.isEmpty
            && captureMonth == nil
            && captureHour == nil
            && sourceId == nil
            && (searchText?.isEmpty ?? true)
    }

    var activeConditionCount: Int {
        var count = 0
        if !cameraBrands.isEmpty { count += 1 }
        if !cameraBodies.isEmpty { count += 1 }
        if !lenses.isEmpty { count += 1 }
        if !sensorFormats.isEmpty { count += 1 }
        if !cameraBrandTerms.isEmpty { count += 1 }
        if !cameraBodyTerms.isEmpty { count += 1 }
        if !lensTerms.isEmpty { count += 1 }
        if !isoRange.isEmpty { count += 1 }
        if !shutterRange.isEmpty { count += 1 }
        if !apertureRange.isEmpty { count += 1 }
        if !mediaSubtypes.isEmpty { count += 1 }
        if !focalRange.isEmpty { count += 1 }
        if !mediaKinds.isEmpty { count += 1 }
        if favoritesOnly { count += 1 }
        if originalOnDeviceOnly { count += 1 }
        if ratingFilter != nil { count += 1 }
        if !flags.isEmpty { count += 1 }
        if captureMonth != nil { count += 1 }
        if captureHour != nil { count += 1 }
        if sourceId != nil { count += 1 }
        if let searchText, !searchText.isEmpty { count += 1 }
        return count
    }

    static let empty = FilterCriteria()

    init() {}

    // MARK: Codable

    private enum CodingKeys: String, CodingKey {
        case cameraBrands, cameraBodies, lenses, sensorFormats
        case cameraBrandTerms, cameraBodyTerms, lensTerms
        case isoRange, shutterRange, apertureRange, focalRange, focalLengthMode
        case mediaKinds, favoritesOnly, searchText
        case originalOnDeviceOnly
        case captureMonth
        case captureHour
        case ratingFilter
        case flags
        case sourceId
    }

    /// Tolerant decode: every key is optional-with-default so stored albums
    /// survive future field additions (JSON persisted in `smart_albums`).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cameraBrands = try c.decodeIfPresent(Set<String>.self, forKey: .cameraBrands) ?? []
        cameraBodies = try c.decodeIfPresent(Set<String>.self, forKey: .cameraBodies) ?? []
        lenses = try c.decodeIfPresent(Set<String>.self, forKey: .lenses) ?? []
        sensorFormats = try c.decodeIfPresent(Set<SensorFormat>.self, forKey: .sensorFormats) ?? []
        cameraBrandTerms = try c.decodeIfPresent([String].self, forKey: .cameraBrandTerms) ?? []
        cameraBodyTerms = try c.decodeIfPresent([String].self, forKey: .cameraBodyTerms) ?? []
        lensTerms = try c.decodeIfPresent([String].self, forKey: .lensTerms) ?? []
        isoRange = try c.decodeIfPresent(NumericRangeFilter.self, forKey: .isoRange) ?? NumericRangeFilter()
        shutterRange = try c.decodeIfPresent(NumericRangeFilter.self, forKey: .shutterRange) ?? NumericRangeFilter()
        apertureRange = try c.decodeIfPresent(NumericRangeFilter.self, forKey: .apertureRange) ?? NumericRangeFilter()
        focalRange = try c.decodeIfPresent(NumericRangeFilter.self, forKey: .focalRange) ?? NumericRangeFilter()
        focalLengthMode = try c.decodeIfPresent(FocalLengthMode.self, forKey: .focalLengthMode) ?? .actual
        mediaKinds = try c.decodeIfPresent(Set<MediaKind>.self, forKey: .mediaKinds) ?? []
        favoritesOnly = try c.decodeIfPresent(Bool.self, forKey: .favoritesOnly) ?? false
        originalOnDeviceOnly = (try? c.decodeIfPresent(Bool.self, forKey: .originalOnDeviceOnly)) ?? false
        captureMonth = try? c.decodeIfPresent(CaptureMonth.self, forKey: .captureMonth)
        // Out of range is no condition, not a filter that matches nothing.
        captureHour = (try? c.decodeIfPresent(Int.self, forKey: .captureHour)).flatMap { $0 }.flatMap { (0..<24).contains($0) ? $0 : nil }
        ratingFilter = try? c.decodeIfPresent(RatingFilter.self, forKey: .ratingFilter)
        // One flag value this build does not know drops that value, not the
        // whole stored criteria.
        flags = Set((try? c.decodeIfPresent([String].self, forKey: .flags))?.compactMap(PhotoFlagFilter.init(rawValue:)) ?? [])
        searchText = try c.decodeIfPresent(String.self, forKey: .searchText)
        sourceId = (try? c.decodeIfPresent(String.self, forKey: .sourceId)).flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 }
    }
}
