#if os(iOS) && DEBUG
import Photos
import SwiftUI

/// A throwaway look at a "photo-first, neutral, one accent" direction for
/// Collections and Utilities — DEBUG only, opened with
/// `-DesignTrial <library|collections|utilities>`. Not wired to the models:
/// photos come straight from PhotoKit, numbers are placeholders.
enum DesignTrial {
    static var startTab: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-DesignTrial") else { return nil }
        return arguments.indices.contains(index + 1) ? arguments[index + 1] : "collections"
    }

    /// `-DesignTrialStyle <native|darkroom|editorial>`.
    static var style: String {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-DesignTrialStyle"),
              arguments.indices.contains(index + 1) else { return "native" }
        return arguments[index + 1]
    }
}

@MainActor @Observable
final class DesignTrialPhotos {
    var assets: [PHAsset] = []

    func load() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)
        assets = result.objects(at: IndexSet(0..<result.count))
    }

    func asset(_ index: Int) -> PHAsset? {
        assets.isEmpty ? nil : assets[index % assets.count]
    }
}

@available(iOS 18.0, *)
struct DesignTrialRoot: View {
    @State private var photos = DesignTrialPhotos()
    @State private var selection = DesignTrial.startTab ?? "collections"

    var body: some View {
        TabView(selection: $selection) {
            Tab("Library", systemImage: "photo.on.rectangle", value: "library") {
                NavigationStack { DesignTrialLibrary(photos: photos) }
            }
            Tab("Collections", systemImage: "rectangle.stack", value: "collections") {
                NavigationStack {
                    switch DesignTrial.style {
                    case "darkroom": DarkroomCollections(photos: photos)
                    case "editorial": EditorialCollections(photos: photos)
                    default: DesignTrialCollections(photos: photos)
                    }
                }
            }
            Tab("Utilities", systemImage: "square.grid.2x2", value: "utilities") {
                NavigationStack {
                    switch DesignTrial.style {
                    case "darkroom": DarkroomUtilities()
                    case "editorial": EditorialUtilities()
                    default: DesignTrialUtilities()
                    }
                }
            }
            Tab(value: "search", role: .search) {
                NavigationStack { Text("Search").navigationTitle("Search") }
            }
        }
        .preferredColorScheme(DesignTrial.style == "darkroom" ? .dark : nil)
        .task { photos.load() }
    }
}

// MARK: - Shared pieces

struct TrialPhoto: View {
    let asset: PHAsset?
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: asset?.localIdentifier) {
                guard let asset else { return }
                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = true
                image = await withCheckedContinuation { continuation in
                    PHImageManager.default().requestImage(
                        for: asset, targetSize: CGSize(width: 1000, height: 1000),
                        contentMode: .aspectFill, options: options
                    ) { image, _ in continuation.resume(returning: image) }
                }
            }
    }
}

private struct TrialSectionHeader: View {
    let title: String
    var showsChevron = true

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.title3.bold())
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
    }
}

private let trialCard = Color(.secondarySystemBackground)

// MARK: - Library

private struct DesignTrialLibrary: View {
    let photos: DesignTrialPhotos

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(0..<max(photos.assets.count * 4, 12), id: \.self) { index in
                    TrialPhoto(asset: photos.asset(index)).aspectRatio(1, contentMode: .fill)
                }
            }
        }
        .navigationTitle("Library")
    }
}

// MARK: - Collections

private struct DesignTrialCollections: View {
    let photos: DesignTrialPhotos

    private let albums = [("Iceland", 48), ("Garden", 12), ("Flowers", 31), ("Waterfalls", 22)]
    private let gear = [("Nikon D800E", "1,284", "most at 24mm"),
                        ("Sony A7 IV", "862", "most at 85mm"),
                        ("iPhone 17 Pro", "3,410", "most at 24mm")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 12) {
                    TrialSectionHeader(title: "On This Day")
                    hero
                }
                VStack(alignment: .leading, spacing: 12) {
                    TrialSectionHeader(title: "Albums")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(Array(albums.enumerated()), id: \.offset) { index, album in
                                VStack(alignment: .leading, spacing: 6) {
                                    TrialPhoto(asset: photos.asset(index + 1))
                                        .frame(width: 156, height: 156)
                                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                                    Text(album.0).font(.subheadline.weight(.semibold))
                                    Text("\(album.1)").font(.footnote).monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
                VStack(alignment: .leading, spacing: 12) {
                    TrialSectionHeader(title: "Your Gear")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(gear, id: \.0) { item in gearCard(item) }
                        }
                    }
                    .scrollClipDisabled()
                }
                VStack(alignment: .leading, spacing: 12) {
                    TrialSectionHeader(title: "Smart Albums")
                    HStack(spacing: 12) {
                        smartAlbum("Golden Hour", count: 214, index: 2)
                        smartAlbum("85mm Portraits", count: 96, index: 4)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .navigationTitle("Collections")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Album", systemImage: "plus") {}
            }
        }
    }

    private var hero: some View {
        TrialPhoto(asset: photos.asset(0))
            .frame(height: 280)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("10 YEARS AGO · 14 MAY")
                        .font(.caption.weight(.semibold)).tracking(0.8)
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Iceland, 2016").font(.title.bold()).foregroundStyle(.white)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 140)
                }
            }
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
    }

    private func gearCard(_ item: (String, String, String)) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(item.0, systemImage: "camera")
                .font(.subheadline.weight(.semibold))
                .labelStyle(.titleAndIcon)
            Spacer(minLength: 16)
            Text(item.1)
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("photos · \(item.2)").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 200, height: 140, alignment: .leading)
        .background(trialCard, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func smartAlbum(_ name: String, count: Int, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TrialPhoto(asset: photos.asset(index))
                .frame(maxWidth: .infinity)
                .frame(height: 110)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
            Text(name).font(.subheadline.weight(.semibold))
            Text("\(count)").font(.footnote).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

// MARK: - Utilities

private struct DesignTrialUtilities: View {
    private let focal: [(String, Double)] = [("14", 0.18), ("24", 1), ("35", 0.46), ("50", 0.62), ("85", 0.34), ("135", 0.2), ("200", 0.12)]
    private let library = [("clock.arrow.circlepath", "Backup", "Up to date"),
                           ("square.on.square", "Duplicates", "2 groups"),
                           ("iphone", "On This iPhone", "6"),
                           ("arrow.down.right.and.arrow.up.left", "Compress Videos", "")]
    private let create = [("rectangle.split.2x2", "Collages", "Make one"),
                          ("film", "Video Projects", "None yet"),
                          ("circle.lefthalf.filled", "HDR", "Merge brackets"),
                          ("square.3.layers.3d.down.right", "Focus Stack", "Sharp front to back"),
                          ("pano", "Panorama", "Stitch a row"),
                          ("arrow.up.left.and.arrow.down.right", "Resize", "For sharing")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                statistics
                VStack(alignment: .leading, spacing: 12) {
                    TrialSectionHeader(title: "Library", showsChevron: false)
                    VStack(spacing: 0) {
                        ForEach(Array(library.enumerated()), id: \.offset) { index, row in
                            if index > 0 { Divider().padding(.leading, 52) }
                            HStack(spacing: 14) {
                                Image(systemName: row.0)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.tint)
                                    .frame(width: 24)
                                Text(row.1)
                                Spacer()
                                Text(row.2).foregroundStyle(.secondary).monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 50)
                        }
                    }
                    .background(trialCard, in: .rect(cornerRadius: 16, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 12) {
                    TrialSectionHeader(title: "Create", showsChevron: false)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                        ForEach(create, id: \.1) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Image(systemName: item.0)
                                    .font(.title2)
                                    .foregroundStyle(.tint)
                                Spacer(minLength: 18)
                                Text(item.1).font(.headline)
                                Text(item.2).font(.footnote).foregroundStyle(.secondary)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
                            .background(trialCard, in: .rect(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .navigationTitle("Utilities")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") {}
            }
        }
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                stat("6", "Photos")
                Spacer()
                stat("3", "Cameras")
                Spacer()
                stat("3", "Lenses")
                Spacer()
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("FOCAL LENGTH")
                    .font(.caption2.weight(.semibold)).tracking(0.8)
                    .foregroundStyle(.secondary)
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(focal, id: \.0) { bucket in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(bucket.1 == 1 ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)))
                                .frame(height: 72 * bucket.1)
                            Text(bucket.0)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(bucket.1 == 1 ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 96, alignment: .bottom)
                Text("Most at 24mm, on the Nikon D800E")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(trialCard, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
#endif
