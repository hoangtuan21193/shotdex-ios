import Foundation

/// One row of a combine screen's Frames list (FS-01.09 §3b).
struct StackFrameRow: Identifiable, Equatable {
    enum Status: Equatable {
        /// Not read yet.
        case waiting
        /// Being read now.
        case loading
        /// In the picture.
        case used
        /// Taken out by the user; tap puts it back.
        case leftOut
        /// The original could not be read — iCloud with no network, mostly.
        case missing
        /// Not the shape most frames share; cannot go in.
        case differentShape
        /// Alignment could not place it; cannot go in.
        case notLinedUp
    }

    let id: String
    let photo: PhotoEditOrigin
    let name: String
    /// `1/4s · f/11`, with `· −2 EV` for an HDR series. Nil when the index
    /// knows nothing about the photo.
    let exposure: String?
    let status: Status

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.exposure == rhs.exposure && lhs.status == rhs.status
    }
}

/// What the index says about one frame.
struct StackFrameDetail: Equatable, Sendable {
    var name: String?
    var shutterSeconds: Double?
    var aperture: Double?
    var iso: Int?

    /// Light the frame took in, in stops: log2(t × ISO / N²). Nil without a
    /// shutter speed; aperture and ISO count only when known.
    var exposureStops: Double? {
        guard let shutterSeconds, shutterSeconds > 0 else { return nil }
        var stops = log2(shutterSeconds)
        if let aperture, aperture > 0 { stops -= 2 * log2(aperture) }
        if let iso, iso > 0 { stops += log2(Double(iso) / 100) }
        return stops
    }
}

/// The exposure line of a Frames row.
enum StackFrameExposure {
    /// The middle frame's exposure — what an HDR row's EV is measured from,
    /// as a bracket is described ("−2, 0, +2"). Nil with no exposures known.
    static func reference(_ details: [StackFrameDetail]) -> Double? {
        let stops = details.compactMap(\.exposureStops).sorted()
        guard !stops.isEmpty else { return nil }
        return stops[stops.count / 2]
    }

    /// `1/4s · f/11`, plus `· +2 EV` when `reference` is given.
    static func text(_ detail: StackFrameDetail?, reference: Double?) -> String? {
        guard let detail else { return nil }
        var parts: [String] = []
        if let shutter = detail.shutterSeconds.flatMap(MetadataFormatter.shutterSpeed) { parts.append(shutter) }
        if let aperture = detail.aperture.flatMap(MetadataFormatter.aperture) { parts.append(aperture) }
        if let reference, let stops = detail.exposureStops { parts.append(evText(stops - reference)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// `0 EV`, `+2 EV`, `−1.3 EV` — whole stops without a decimal, a real
    /// minus sign.
    static func evText(_ offset: Double) -> String {
        let rounded = (offset * 10).rounded() / 10
        if rounded == 0 { return "0 EV" }
        let magnitude = abs(rounded)
        let number = magnitude == magnitude.rounded() ? String(Int(magnitude)) : String(format: "%.1f", magnitude)
        return "\(rounded > 0 ? "+" : "\u{2212}")\(number) EV"
    }
}
