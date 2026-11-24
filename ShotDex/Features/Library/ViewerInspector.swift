#if os(iOS)
import MapKit
import Photos
import SwiftUI

/// The photo viewer's inspector in the iPad frame (FS-21.02 §3, board
/// `IP_Viewer`, row 22f2): a 360pt column beside the pushed viewer, or the
/// 576pt sheet with Done between 700 and 1099pt (`shellInspector`). Same
/// order as the Mac's viewer inspector (FS-18.02 §6): Rating and Flag — the
/// one control that edits, so it comes first — Histogram, Caption and
/// Keywords, Camera and Lens, Location, File; then **Get Info**, which lives
/// here and not in a window of its own (few-windows rule, 2026-11-23): the
/// photo's curated facts two to a row, and every raw field behind Show All
/// Raw Metadata. No "Photo Info" title and no Done in the column — the
/// toolbar's Hide Inspector closes it.
struct ViewerInspector: View {
    let asset: PHAsset?
    let metadata: PhotoMetadata?
    let marks: PhotoMarkSummary?
    /// Only the device's copy is here (FS-02.06 AC-1).
    let isOriginalInCloud: Bool
    /// ⌘I or the File section's Get Info: scroll there, then clear it.
    @Binding var scrollsToGetInfo: Bool

    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The curated and raw facts: the index's at once, the file's once
    /// Get Info is on screen (reading the original may download it).
    @State private var report: AssetMetadataReport?
    @State private var reportId: String?
    @State private var isReadingFile = false
    /// The photo whose file has been read (or is being read): one read each.
    @State private var readFileId: String?
    @State private var place: ResolvedPlace?
    @State private var histogram: HistogramBins?
    @State private var sourceName: String?
    @State private var isRawMetadataShown = false
    /// ⌘I asked while the file was still being read: the rows change when
    /// it lands (measured: the list went back to the top), so scroll again then.
    @State private var scrollsAfterRead = false

    private static let getInfoID = "viewer.inspector.getInfo"
    /// The fact rows' name column (board `IP_Viewer`: 96).
    @ScaledMetric(relativeTo: .body) private var labelWidth: CGFloat = 96

    private var photoId: String? { metadata?.assetId ?? asset?.localIdentifier }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ratingSection
                histogramSection
                captionSection
                cameraSection
                locationSection
                fileSection
                getInfoSection
            }
            .listStyle(.insetGrouped)
            .modifier(HardTopScrollEdge())
            // Opaque, as the board draws it: the iOS 26 inspector is glass,
            // and the photo and filmstrip under it bled through the facts.
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            // Inspector rows 44 (FS-21.01 §4), taller with the text.
            .environment(\.defaultMinListRowHeight, AppTheme.Size.minTouch)
            .onChange(of: scrollsToGetInfo, initial: true) { _, scrolls in
                guard scrolls else { return }
                // Asked for: the file is read now, iCloud or not.
                if asset != nil, readFileId != photoId || isReadingFile { scrollsAfterRead = true }
                Task { await readFile(allowingCloud: true) }
                // After the sheet or column has laid out its rows.
                DispatchQueue.main.async {
                    withAnimation(AppTheme.Motion.standard) { proxy.scrollTo(Self.getInfoID, anchor: .top) }
                    scrollsToGetInfo = false
                }
            }
            .onChange(of: isReadingFile) { _, reading in
                guard !reading, scrollsAfterRead else { return }
                scrollsAfterRead = false
                DispatchQueue.main.async {
                    withAnimation(AppTheme.Motion.standard) { proxy.scrollTo(Self.getInfoID, anchor: .top) }
                }
            }
        }
        .task(id: photoId) { await loadFacts() }
        .task(id: histogramKey) { await loadHistogram() }
        // The file's facts once the page has settled, and only when the
        // original is on the device — paging through iCloud photos must not
        // start a download each (R1). Get Info, ⌘I or the raw fields ask.
        .task(id: histogramKey) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, !isOriginalInCloud else { return }
            await readFile(allowingCloud: false)
        }
        .onChange(of: isRawMetadataShown) { _, shown in
            if shown { Task { await readFile(allowingCloud: true) } }
        }
    }

    // MARK: Rating and Flag

    private var ratingSection: some View {
        Section {
            starsRow
            Picker(MarkCopy.flag, selection: flagBinding) {
                Text("None", comment: "iPad viewer inspector: the photo has no flag").tag(FlagChoice.none)
                Text(MarkCopy.pick).tag(FlagChoice.pick)
                Text(MarkCopy.reject).tag(FlagChoice.reject)
            }
            .pickerStyle(.segmented)
            .disabled(photoId == nil)
        } header: {
            sectionHeader(String(localized: "Rating and Flag", comment: "iPad viewer inspector section: the photo's stars and Pick/Reject"))
        }
    }

    /// Five 44pt stars (board); the same stars again clears them, as in Photos.
    private var starsRow: some View {
        let rating = marks?.rating ?? 0
        return HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    apply(.rate(rating == star ? 0 : star))
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(star <= rating ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                        .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityLabel(MarkCopy.starsAccessibility(star))
                .accessibilityAddTraits(star == rating ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(MarkCopy.rating)
        .accessibilityValue(rating > 0 ? MarkCopy.starsAccessibility(rating) : MarkCopy.noRating)
        .disabled(photoId == nil)
        .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.sm, bottom: 0, trailing: AppTheme.Spacing.lg))
    }

    private enum FlagChoice: Hashable {
        case none, pick, reject
    }

    private var flagBinding: Binding<FlagChoice> {
        Binding {
            switch marks?.flag {
            case .pick?: .pick
            case .reject?: .reject
            default: .none
            }
        } set: { choice in
            switch choice {
            case .none: apply(.flag(nil))
            case .pick: apply(.flag(.pick))
            case .reject: apply(.flag(.reject))
            }
        }
    }

    private func apply(_ action: MarkKeyAction) {
        guard let photoId else { return }
        let marks = dependencies.photoMarks
        Task { _ = await marks.apply(action, to: [photoId]) }
    }

    // MARK: Histogram

    private var histogramSection: some View {
        Section {
            HistogramShape(bins: histogram)
                .frame(height: 48)
                .listRowInsets(EdgeInsets(top: AppTheme.Spacing.sm, leading: AppTheme.Spacing.lg,
                                          bottom: AppTheme.Spacing.sm, trailing: AppTheme.Spacing.lg))
        } header: {
            sectionHeader(String(localized: "Histogram"))
        }
    }

    private var histogramKey: String {
        "\(photoId ?? "")-\(isOriginalInCloud)"
    }

    /// A 256pt rendition, read locally (a histogram never starts a
    /// download), binned off the main actor; empty until it arrives.
    private func loadHistogram() async {
        histogram = nil
        guard let asset else { return }
        // A small local rendition: a superseded one finishes at once and is dropped below.
        let image: UIImage? = await withCheckedContinuation { continuation in
            var resumed = false
            var degraded: UIImage?
            _ = photoLibrary.requestThumbnail(
                for: asset,
                targetSize: CGSize(width: 256, height: 256),
                contentMode: .aspectFit,
                allowNetwork: false
            ) { image, delivery in
                guard !resumed else { return }
                // The degraded rendition is a few dozen pixels: wait for
                // the final one, keeping the first in case none comes.
                if delivery.isDegraded {
                    degraded = degraded ?? image
                    return
                }
                resumed = true
                continuation.resume(returning: image ?? degraded)
            }
        }
        guard !Task.isCancelled, let cgImage = image?.cgImage else { return }
        let bins = await Task.detached(priority: .utility) { HistogramBins(cgImage) }.value
        guard !Task.isCancelled else { return }
        histogram = bins
    }

    // MARK: Caption and Keywords

    /// Photos' own caption and keywords (FS-02.07 §4) — iOS 27; below it
    /// there is nothing to read or write, and the section is not drawn.
    @ViewBuilder
    private var captionSection: some View {
        if ExtendedMetadataSupport.isAvailable, let asset, let service = dependencies.captionKeywords {
            CaptionKeywordSection(assetId: asset.localIdentifier, service: service)
                .id(asset.localIdentifier)
        }
    }

    // MARK: Camera and Lens

    private var cameraSection: some View {
        Section {
            let camera = metadata?.normalizedCameraModel ?? metadata?.cameraModel
            let lens = metadata?.normalizedLensModel ?? metadata?.lensModel
            // Nothing at all: one line says so, not two dashes over it (R1).
            if camera != nil || lens != nil || hasExposure {
                factRow(String(localized: "Camera"), camera)
                factRow(String(localized: "Lens"), lens)
            }
            if hasExposure {
                exposureTiles
            } else {
                Text("No camera data", comment: "iPad viewer inspector: the photo has no ISO, focal length, aperture or shutter")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let line = exposureLine {
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } header: {
            sectionHeader(String(localized: "Camera and Lens", comment: "iPad viewer inspector section"))
        }
    }

    private var hasExposure: Bool {
        metadata?.iso != nil || metadata?.focalLength != nil || metadata?.aperture != nil || metadata?.shutterSpeedDisplay != nil
    }

    /// ISO · Focal · Aperture · Shutter, four across; two by two at the
    /// accessibility sizes, where four would not fit 360pt (AC-32).
    private var exposureTiles: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 6),
            count: dynamicTypeSize.isAccessibilitySize ? 2 : 4
        )
        return LazyVGrid(columns: columns, spacing: 6) {
            exposureTile(metadata?.iso.map(String.init), String(localized: "ISO"))
            exposureTile(metadata?.focalLength.map { "\(Int($0.rounded())) mm" }, String(localized: "Focal"))
            exposureTile(metadata?.aperture.map { "f/" + $0.formatted(.number.precision(.fractionLength(0...1))) }, String(localized: "Aperture"))
            exposureTile(metadata?.shutterSpeedDisplay.map(LibraryListColumn.shutterText), String(localized: "Shutter"))
        }
        .padding(.vertical, AppTheme.Spacing.xs)
    }

    private func exposureTile(_ value: String?, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text(value ?? "—")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.8)
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? AppTheme.Spacing.xs : 0)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? String(localized: "Unknown", comment: "VoiceOver: an exposure value the photo does not have"))
    }

    /// "−0.3 EV · Aperture Priority · Multi-segment" — once the file's
    /// facts are read (the index does not keep them).
    private var exposureLine: String? {
        guard let report, reportId == photoId else { return nil }
        let wanted = [
            String(localized: "Exposure Compensation", comment: "Info panel row label"),
            String(localized: "Exposure Program", comment: "Info panel row label"),
            String(localized: "Metering", comment: "Info panel row label"),
        ]
        let rows = report.usefulSections.flatMap(\.rows)
        let parts = wanted.compactMap { key in rows.first { $0.key == key }?.value }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Location

    private var coordinate: CLLocationCoordinate2D? {
        if let latitude = metadata?.latitude, let longitude = metadata?.longitude {
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        guard let location = currentReport?.location else { return nil }
        return CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
    }

    private var currentReport: AssetMetadataReport? { reportId == photoId ? report : nil }

    @ViewBuilder
    private var locationSection: some View {
        Section {
            if let coordinate {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                )), interactionModes: []) {
                    Marker(place?.displayTitle ?? "", coordinate: coordinate)
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
                // A new photo, a new place: the map does not follow on its own.
                .id("\(coordinate.latitude),\(coordinate.longitude)")
                // The place and coordinates below say it in words.
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if let title = place?.displayTitle {
                        Text(title)
                    }
                    Text(coordinateText(coordinate))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text("No location data")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } header: {
            sectionHeader(String(localized: "Location"))
        }
    }

    /// "35.516700, 138.751900 · 862 m" — the panel's coordinate form, then
    /// the altitude when the file has one.
    private func coordinateText(_ coordinate: CLLocationCoordinate2D) -> String {
        let point = String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude)
        guard let altitude = currentReport?.location?.altitude, abs(altitude) >= 0.5 else { return point }
        let height = Measurement(value: altitude.rounded(), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided))
        return "\(point) · \(height)"
    }

    // MARK: File

    private var fileSection: some View {
        Section {
            factRow(String(localized: "Source"), sourceName ?? (asset != nil ? String(localized: "Photos Library") : nil))
            factRow(String(localized: "Original"), originalText)
            factRow(String(localized: "Dimensions"), dimensionsText)
        } header: {
            HStack(alignment: .firstTextBaseline) {
                sectionHeader(String(localized: "File"))
                Spacer(minLength: AppTheme.Spacing.sm)
                // Board `IP_Viewer`: Get Info beside File, now a jump down
                // to the section rather than a window (few-windows rule).
                Button {
                    scrollsToGetInfo = true
                } label: {
                    Text("Get Info")
                        .font(.subheadline.weight(.medium))
                        // The board's accentText: `accentFill`'s values, readable on both backgrounds.
                        .foregroundStyle(AppAccent.fill)
                }
                .buttonStyle(.plain)
                .textCase(nil)
                .frame(minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
                .hoverEffect(.highlight)
                .accessibilityHint(Text("Shows every fact the file holds", comment: "VoiceOver hint: the viewer inspector's Get Info button"))
            }
        }
    }

    /// "In iCloud · 48.2 MB", or the size alone when the original is here
    /// (FS-21.02 §3: Status is only Original · In iCloud in the frame).
    private var originalText: String? {
        let size = metadata?.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
        guard isOriginalInCloud else { return size }
        let inCloud = String(localized: "In iCloud")
        guard let size else { return inCloud }
        return String(localized: "\(inCloud) · \(size)", comment: "iPad viewer inspector: where the original is, then its size")
    }

    private var dimensionsText: String? {
        guard let width = metadata?.width, let height = metadata?.height, width > 0, height > 0 else { return nil }
        let megapixels = (Double(width * height) / 1_000_000).formatted(.number.precision(.fractionLength(1)))
        return String(localized: "\(width) × \(height) · \(megapixels) MP", comment: "iPad viewer inspector: pixel dimensions, then megapixels")
    }

    // MARK: Get Info

    /// Get Info, in the inspector (few-windows rule, 2026-11-23): FS-02.03
    /// §3's curated sections in their order, two facts a row (one at the
    /// accessibility sizes), and the raw fields behind a disclosure.
    @ViewBuilder
    private var getInfoSection: some View {
        Section {
            if let report = currentReport {
                let sections = report.usefulSections.filter { $0.title != String(localized: "Location") }
                if sections.isEmpty {
                    Text("Couldn't read metadata for this item.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .id(Self.getInfoID)
                }
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                        Text(section.title)
                            .font(.subheadline.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        CompactMetadataGrid(rows: section.rows)
                    }
                    .padding(.vertical, AppTheme.Spacing.xs)
                    // ⌘I lands on the first row (a `List` scrolls to rows, not headers).
                    .id(index == 0 ? Self.getInfoID : "viewer.inspector.\(section.id)")
                }
                rawMetadata(report)
            } else if asset == nil {
                // A file photo: its facts are the rows above; nothing more to read here.
                Text("Couldn't read metadata for this item.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .id(Self.getInfoID)
            } else {
                HStack(spacing: AppTheme.Spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Reading photo info…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .id(Self.getInfoID)
            }
        } header: {
            sectionHeader(String(localized: "Get Info"))
        }
    }

    @ViewBuilder
    private func rawMetadata(_ report: AssetMetadataReport) -> some View {
        DisclosureGroup(isExpanded: $isRawMetadataShown) {
            ForEach(report.rawSections) { section in
                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    Text(section.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.rows) { row in
                        rawRow(row)
                    }
                }
                .padding(.vertical, AppTheme.Spacing.xs)
            }
        } label: {
            HStack {
                Text("Show All Raw Metadata")
                Spacer(minLength: AppTheme.Spacing.sm)
                if isReadingFile { ProgressView().controlSize(.small) }
            }
        }
        .disabled(isReadingFile)
    }

    @ViewBuilder
    private func rawRow(_ row: MetadataReportRow) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm))
        layout {
            Text(row.key)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: AppTheme.Spacing.sm) }
            Text(row.value)
                .font(.caption.monospaced())
                .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }

    // MARK: Pieces

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            // The label colour itself: a header's hierarchical `.secondary`
            // came out near tertiary on the grouped background (R1, ~2:1).
            .foregroundStyle(Color(.secondaryLabel))
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }

    /// "Camera   Sony A7 IV": name then value, side by side; stacked at the
    /// accessibility sizes so neither is cut (AC-32). Nothing to say → "—".
    @ViewBuilder
    private func factRow(_ name: String, _ value: String?) -> some View {
        let text = (value?.isEmpty == false ? value : nil) ?? "—"
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.md))
        layout {
            // Label 17, value 15 (FS-21.01 §4).
            Text(name)
                .foregroundStyle(.secondary)
                .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? nil : labelWidth, alignment: .leading)
            Text(text)
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(text == "—" ? String(localized: "Unknown", comment: "VoiceOver: an exposure value the photo does not have") : text)
    }

    // MARK: Loading

    /// The index's facts, the place and the source: cheap, on every photo.
    private func loadFacts() async {
        let id = photoId
        isRawMetadataShown = false
        // A read already started for this photo (⌘I can come first) keeps
        // its flags; any other photo is read afresh when it comes back (R2).
        if readFileId != id {
            readFileId = nil
            isReadingFile = false
            scrollsAfterRead = false
        }
        // The index's report at once (no read of the file).
        if let asset {
            if reportId != id || readFileId != id {
                report = AssetMetadataReader.indexedReport(for: asset, metadata: metadata)
                reportId = report == nil ? nil : id
            }
        } else {
            report = nil
            reportId = nil
        }
        place = nil
        sourceName = nil
        guard let id else { return }
        if let stored = try? dependencies.placeStore.place(assetId: id) {
            place = stored
        } else if let coordinate {
            let found = await dependencies.placeGeocoding.place(latitude: coordinate.latitude, longitude: coordinate.longitude)
            guard !Task.isCancelled, photoId == id else { return }
            place = found
        }
        // A file photo's source by name; a Photos asset reads "Photos Library".
        if asset == nil {
            let details = try? await LibraryTableQueries(database: dependencies.database).details(ids: [id])
            guard !Task.isCancelled, photoId == id else { return }
            sourceName = details?[id]?.sourceName
        }
    }

    /// Reads the file's own metadata (ImageIO): the full Get Info, the raw
    /// fields and the exposure line. Once per photo, when Get Info shows.
    private func readFile(allowingCloud: Bool) async {
        guard let asset, let id = photoId, readFileId != id else { return }
        // On its own (page settled) only while the original is here.
        guard allowingCloud || !isOriginalInCloud else { return }
        readFileId = id
        isReadingFile = true
        defer { if photoId == id { isReadingFile = false } }
        let loaded = await AssetMetadataReader.load(for: asset, indexedMetadata: metadata)
        // A read for a photo since left is dropped; that photo reads again when it is back.
        guard photoId == id else {
            if readFileId == id { readFileId = nil }
            return
        }
        report = loaded
        reportId = id
    }
}

/// iOS 26: facts scrolled up under the glass toolbar stop at a hard edge
/// instead of showing through it (R1: "Get Info" sat behind Edit).
private struct HardTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            content
        }
    }
}

/// The histogram's three channels as soft overlapping areas and the
/// luminance as a line (board `IP_Viewer`, as the Mac's `MacViewerHistogram`).
private struct HistogramShape: View {
    let bins: HistogramBins?

    var body: some View {
        Canvas { context, size in
            guard let bins else { return }
            for (channel, color) in [(bins.blue, Color(.systemBlue)), (bins.green, Color(.systemGreen)), (bins.red, Color(.systemRed))] {
                context.fill(Self.area(channel, peak: bins.peak, in: size), with: .color(color.opacity(0.40)))
            }
            let luma = zip(zip(bins.red, bins.green), bins.blue).map { ($0.0 + $0.1 + $1) / 3 }
            context.stroke(Self.area(luma, peak: bins.peak, in: size), with: .style(.secondary), lineWidth: 1)
        }
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.sm, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(Text("Histogram"))
        .accessibilityValue(bins.map(HistogramBins.spoken) ?? "")
    }

    private static func area(_ values: [Float], peak: Float, in size: CGSize) -> Path {
        var path = Path()
        guard values.count > 1, peak > 0 else { return path }
        path.move(to: CGPoint(x: 0, y: size.height))
        for (index, value) in values.enumerated() {
            let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
            path.addLine(to: CGPoint(x: x, y: size.height * (1 - CGFloat(min(value / peak, 1)) * 0.92)))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        return path
    }
}
#endif
