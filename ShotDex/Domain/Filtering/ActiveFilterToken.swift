import Foundation

/// One active quick-filter condition as a removable chip: the Library's
/// token bar and the smart album's conditions bar on iOS, the filter bar on
/// the Mac (FS-18.02 §5). Apart from SwiftUI so both platforms — and the
/// tests — read the same list.
///
/// `label` is the iOS chip, one string ("ISO 3200–12800"). The Mac chip
/// splits it into a dim `field` and the `value` (board `MAC_FilterPopover`:
/// "Camera  Canon EOS R6 Mark II"); a condition that names itself ("Picks",
/// "★ ≥ 3") has no field.
struct ActiveFilterToken: Identifiable {
    var id: String
    var label: String
    var field: String?
    var value: String
    var removalAccessibilityLabel: String
    var clear: (inout FilterCriteria) -> Void

    init(
        id: String,
        label: String,
        field: String? = nil,
        value: String? = nil,
        removalAccessibilityLabel: String,
        clear: @escaping (inout FilterCriteria) -> Void
    ) {
        self.id = id
        self.label = label
        self.field = field
        self.value = value ?? label
        self.removalAccessibilityLabel = removalAccessibilityLabel
        self.clear = clear
    }

    /// Every condition `criteria` holds, in chip order. `sourceNames` names
    /// the Source ▸ choice by id; a source it does not know reads "Source".
    static func tokens(for criteria: FilterCriteria, sourceNames: [String: String] = [:]) -> [ActiveFilterToken] {
        var result: [ActiveFilterToken] = []
        // First: the source is the widest cut — every other chip narrows
        // inside it (FS-19.04 §5).
        if let sourceId = criteria.sourceId {
            let field = String(localized: "Source", comment: "Filter chip key (Mac bar) and fallback label (iOS chip): the photo library, folder, drive or server a copy lives in")
            let name = sourceNames[sourceId] ?? field
            result.append(
                ActiveFilterToken(
                    id: "source",
                    label: name,
                    field: field,
                    removalAccessibilityLabel: String(localized: "Remove source filter \(name)",
                                                      comment: "VoiceOver: the remove button of the Library's Source chip; the argument is the source name (NAS Home)")
                ) { $0.sourceId = nil }
            )
        }
        let brandField = String(localized: "Brand", comment: "Mac filter bar chip key: camera brand")
        let cameraField = String(localized: "Camera", comment: "Mac filter bar chip key: camera body")
        let lensField = String(localized: "Lens", comment: "Mac filter bar chip key: lens")
        for brand in criteria.cameraBrands.sorted() {
            result.append(
                ActiveFilterToken(
                    id: "brand-\(brand)",
                    label: brand,
                    field: brandField,
                    removalAccessibilityLabel: String(localized: "Remove camera brand filter \(brand)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is a camera brand")
                ) { $0.cameraBrands.remove(brand) }
            )
        }
        for body in criteria.cameraBodies.sorted() {
            result.append(
                ActiveFilterToken(
                    id: "body-\(body)",
                    label: body,
                    field: cameraField,
                    removalAccessibilityLabel: String(localized: "Remove camera filter \(body)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is a camera model")
                ) { $0.cameraBodies.remove(body) }
            )
        }
        for lens in criteria.lenses.sorted() {
            result.append(
                ActiveFilterToken(
                    id: "lens-\(lens)",
                    label: lens,
                    field: lensField,
                    removalAccessibilityLabel: String(localized: "Remove lens filter \(lens)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is a lens")
                ) { $0.lenses.remove(lens) }
            )
        }
        for format in criteria.sensorFormats.sorted(by: { $0.rawValue < $1.rawValue }) {
            result.append(
                ActiveFilterToken(
                    id: "sensor-\(format.rawValue)",
                    label: format.displayName,
                    field: String(localized: "Sensor", comment: "Mac filter bar chip key: sensor format"),
                    removalAccessibilityLabel: String(localized: "Remove sensor format filter \(format.displayName)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is a sensor format")
                ) { $0.sensorFormats.remove(format) }
            )
        }

        // Free-typed contains terms remain individually editable without the
        // verbose "Brand:" / "Camera:" / "Lens:" prefixes.
        for (index, term) in criteria.cameraBrandTerms.enumerated() {
            result.append(
                ActiveFilterToken(
                    id: "brand-term-\(index)-\(term)",
                    label: term,
                    field: brandField,
                    removalAccessibilityLabel: String(localized: "Remove camera brand search term \(term)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is typed text matched against camera brands")
                ) { $0.cameraBrandTerms.removeAll { $0 == term } }
            )
        }
        for (index, term) in criteria.cameraBodyTerms.enumerated() {
            result.append(
                ActiveFilterToken(
                    id: "body-term-\(index)-\(term)",
                    label: term,
                    field: cameraField,
                    removalAccessibilityLabel: String(localized: "Remove camera search term \(term)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is typed text matched against camera models")
                ) { $0.cameraBodyTerms.removeAll { $0 == term } }
            )
        }
        for (index, term) in criteria.lensTerms.enumerated() {
            result.append(
                ActiveFilterToken(
                    id: "lens-term-\(index)-\(term)",
                    label: term,
                    field: lensField,
                    removalAccessibilityLabel: String(localized: "Remove lens search term \(term)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is typed text matched against lenses")
                ) { $0.lensTerms.removeAll { $0 == term } }
            )
        }

        if !criteria.isoRange.isEmpty {
            let value = rangeValue(criteria.isoRange) { NumericFieldKind.int.format($0) }
            result.append(
                ActiveFilterToken(
                    id: "iso",
                    label: "ISO \(value)",
                    field: String(localized: "ISO", comment: "Mac filter bar chip key: ISO range"),
                    value: value,
                    removalAccessibilityLabel: String(localized: "Remove ISO filter",
                                                       comment: "VoiceOver: remove button on the ISO range filter chip")
                ) { $0.isoRange = NumericRangeFilter() }
            )
        }
        if !criteria.shutterRange.isEmpty {
            let value = rangeValue(criteria.shutterRange) { MetadataFormatter.shutterSpeed($0) ?? String($0) }
            result.append(
                ActiveFilterToken(
                    id: "shutter",
                    label: "shutter \(value)",
                    field: String(localized: "Shutter", comment: "Mac filter bar chip key: shutter speed range"),
                    value: value,
                    removalAccessibilityLabel: String(localized: "Remove shutter speed filter",
                                                       comment: "VoiceOver: remove button on the shutter speed range filter chip")
                ) { $0.shutterRange = NumericRangeFilter() }
            )
        }
        if !criteria.apertureRange.isEmpty {
            result.append(
                ActiveFilterToken(
                    id: "aperture",
                    label: "f \(rangeValue(criteria.apertureRange) { NumericFieldKind.double.format($0) })",
                    field: String(localized: "Aperture", comment: "Mac filter bar chip key: aperture range"),
                    value: rangeValue(criteria.apertureRange) { "f/" + NumericFieldKind.double.format($0) },
                    removalAccessibilityLabel: String(localized: "Remove aperture filter",
                                                       comment: "VoiceOver: remove button on the aperture range filter chip")
                ) { $0.apertureRange = NumericRangeFilter() }
            )
        }
        if !criteria.focalRange.isEmpty {
            let isEquivalent = criteria.focalLengthMode == .equivalent
            let value = rangeValue(criteria.focalRange) { MetadataFormatter.focalLength($0) ?? String($0) }
            result.append(
                ActiveFilterToken(
                    id: "focal",
                    label: "\(isEquivalent ? "focal eq" : "focal") \(value)",
                    field: isEquivalent
                        ? String(localized: "Focal (FF)", comment: "Mac filter bar chip key: full-frame equivalent focal length range")
                        : String(localized: "Focal", comment: "Mac filter bar chip key: focal length range"),
                    value: value,
                    removalAccessibilityLabel: String(localized: "Remove focal length filter",
                                                       comment: "VoiceOver: remove button on the focal length range filter chip")
                ) { $0.focalRange = NumericRangeFilter() }
            )
        }
        for kind in criteria.mediaKinds.sorted(by: { $0.rawValue < $1.rawValue }) {
            result.append(
                ActiveFilterToken(
                    id: "media-\(kind.rawValue)",
                    label: kind.displayName,
                    removalAccessibilityLabel: String(localized: "Remove media type filter \(kind.displayName)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is Photo or Video")
                ) { $0.mediaKinds.remove(kind) }
            )
        }
        for subtype in criteria.mediaSubtypes.sorted(by: { $0.rawValue < $1.rawValue }) {
            result.append(
                ActiveFilterToken(
                    id: "subtype-\(subtype.rawValue)",
                    label: subtype.title,
                    removalAccessibilityLabel: String(localized: "Remove capture kind filter \(subtype.title)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is a capture kind such as Panorama")
                ) { $0.mediaSubtypes.remove(subtype) }
            )
        }
        if let month = criteria.captureMonth {
            let name = month.abbreviatedName()
            result.append(
                ActiveFilterToken(
                    id: "month",
                    label: name,
                    removalAccessibilityLabel: String(localized: "Remove month filter \(name)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is a month")
                ) { $0.captureMonth = nil }
            )
        }
        if let hour = criteria.captureHour {
            let name = CaptureHour.rangeLabel(hour)
            result.append(
                ActiveFilterToken(
                    id: "hour",
                    label: name,
                    field: String(localized: "Time", comment: "Mac filter bar chip key: the clock hour a photo was taken in (18:00–18:59)"),
                    removalAccessibilityLabel: String(localized: "Remove time of day filter \(name)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is an hour range such as 18:00–18:59")
                ) { $0.captureHour = nil }
            )
        }
        if criteria.favoritesOnly {
            result.append(
                ActiveFilterToken(
                    id: "favorite",
                    label: String(localized: "Favorite", comment: "Filter chip: only favorite photos are shown"),
                    removalAccessibilityLabel: String(localized: "Remove favorite filter",
                                                       comment: "VoiceOver: remove button on the Favorite filter chip")
                ) { $0.favoritesOnly = false }
            )
        }
        if criteria.originalOnDeviceOnly {
            let title = OriginalPresence.filterTitle
            result.append(
                ActiveFilterToken(
                    id: "originalOnDevice",
                    label: title,
                    removalAccessibilityLabel: String(localized: "Remove filter \(title)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is the filter's name")
                ) { $0.originalOnDeviceOnly = false }
            )
        }
        if let rating = criteria.ratingFilter {
            result.append(
                ActiveFilterToken(
                    id: "rating",
                    label: MarkCopy.ratingChip(rating),
                    removalAccessibilityLabel: MarkCopy.ratingChipAccessibility(rating)
                ) { $0.ratingFilter = nil }
            )
        }
        for flag in PhotoFlagFilter.allCases where criteria.flags.contains(flag) {
            result.append(
                ActiveFilterToken(
                    id: "flag-\(flag.rawValue)",
                    label: MarkCopy.flagFilterName(flag),
                    removalAccessibilityLabel: MarkCopy.flagChipAccessibility(flag)
                ) { $0.flags.remove(flag) }
            )
        }
        if let text = criteria.searchText, !text.isEmpty {
            for (index, term) in SearchParser.editableTokens(in: text).enumerated() {
                result.append(
                    ActiveFilterToken(
                        id: "search-\(index)-\(term)",
                        label: term,
                        removalAccessibilityLabel: String(localized: "Remove search term \(term)",
                                                       comment: "VoiceOver: remove button on a filter chip; the argument is one word of the search")
                    ) {
                        $0.searchText = SearchParser.removingEditableToken(at: index, from: text)
                    }
                )
            }
        }
        return result
    }

    /// "3200–12800", "≥ 400", "85mm" — the range without its field.
    static func rangeValue(_ range: NumericRangeFilter, format: (Double) -> String) -> String {
        switch (range.lowerBound, range.upperBound) {
        case let (lower?, upper?) where lower == upper:
            format(lower)
        case let (lower?, upper?):
            "\(format(lower))–\(format(upper))"
        case let (lower?, nil):
            "≥ \(format(lower))"
        case let (nil, upper?):
            "≤ \(format(upper))"
        case (nil, nil):
            ""
        }
    }
}
