#if os(iOS) && DEBUG
import SwiftUI

// Two more directions for the DEBUG design trial (`-DesignTrialStyle`):
// "darkroom" — always dark, hairlines, monospaced readouts (Halide, Lightroom);
// "editorial" — paper white, serif headlines, index lists (VSCO, a magazine).

private let trialAlbums = [("Iceland", 48), ("Garden", 12), ("Flowers", 31), ("Waterfalls", 22)]
private let trialLibraryRows = [("clock.arrow.circlepath", "Backup", "Up to date"),
                                ("square.on.square", "Duplicates", "2 groups"),
                                ("iphone", "On This iPhone", "6 photos"),
                                ("arrow.down.right.and.arrow.up.left", "Compress Videos", "")]
private let trialCreateRows = [("rectangle.split.2x2", "Collages", "Make one"),
                               ("film", "Video Projects", "None yet"),
                               ("circle.lefthalf.filled", "HDR", "Merge brackets"),
                               ("square.3.layers.3d.down.right", "Focus Stack", "Sharp front to back"),
                               ("pano", "Panorama", "Stitch a row"),
                               ("arrow.up.left.and.arrow.down.right", "Resize", "For sharing")]

/// A focal-length histogram with a peak at 24mm and a smaller one at 85mm.
private let trialHistogram: [Double] = (0..<44).map { index in
    let x = Double(index)
    let value = 0.08 + 0.92 * exp(-pow(x - 9, 2) / 14) + 0.38 * exp(-pow(x - 27, 2) / 30)
        + 0.05 * sin(x * 1.7)
    return min(1, max(0.04, value))
}

// MARK: - Darkroom

private enum Darkroom {
    static let background = Color(red: 0.043, green: 0.043, blue: 0.047)
    static let panel = Color(red: 0.086, green: 0.086, blue: 0.094)
    static let hairline = Color.white.opacity(0.1)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

private struct DarkroomLabel: View {
    let text: String
    var trailing: String?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(text.uppercased())
                    .font(Darkroom.mono(11, .medium)).tracking(1.4)
                    .foregroundStyle(.secondary)
                Spacer()
                if let trailing {
                    Text(trailing.uppercased()).font(Darkroom.mono(11)).foregroundStyle(.tertiary)
                }
            }
            Rectangle().fill(Darkroom.hairline).frame(height: 1)
        }
    }
}

struct DarkroomCollections: View {
    let photos: DesignTrialPhotos

    private let gear = [("Nikon D800E", "NIKKOR 24–70 f/2.8 · MOST AT 24MM", 1284, 0.92),
                        ("Sony A7 IV", "FE 85 f/1.8 · MOST AT 85MM", 862, 0.62),
                        ("iPhone 17 Pro", "MAIN 24MM · MOST AT 24MM", 410, 0.3)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                hero
                VStack(alignment: .leading, spacing: 14) {
                    DarkroomLabel(text: "Albums", trailing: "04")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 18) {
                        ForEach(Array(trialAlbums.enumerated()), id: \.offset) { index, album in
                            VStack(alignment: .leading, spacing: 8) {
                                TrialPhoto(asset: photos.asset(index + 1))
                                    .aspectRatio(4 / 5, contentMode: .fit)
                                    .clipShape(.rect(cornerRadius: 4))
                                HStack(alignment: .firstTextBaseline) {
                                    Text(album.0).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text("\(album.1)").font(Darkroom.mono(12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                VStack(alignment: .leading, spacing: 0) {
                    DarkroomLabel(text: "Gear", trailing: "3 bodies")
                    ForEach(gear, id: \.0) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.0).font(.body.weight(.medium))
                                Spacer()
                                Text(item.2.formatted()).font(Darkroom.mono(15, .medium))
                            }
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Darkroom.hairline)
                                    Capsule().fill(.tint).frame(width: proxy.size.width * item.3)
                                }
                            }
                            .frame(height: 3)
                            Text(item.1).font(Darkroom.mono(10)).tracking(0.6).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) { Rectangle().fill(Darkroom.hairline).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) {
            // The status bar over scrolled photos needs a scrim of its own.
            LinearGradient(colors: [Darkroom.background, Darkroom.background.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 70)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .background(Darkroom.background)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var hero: some View {
        TrialPhoto(asset: photos.asset(0))
            .frame(height: 520)
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 160)
            }
            .overlay(alignment: .topLeading) {
                HStack {
                    Text("Collections").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: .circle)
                }
                .padding(.horizontal, 20)
                .padding(.top, 64)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ON THIS DAY — 14.05.2016")
                        .font(Darkroom.mono(11, .medium)).tracking(1.4)
                        .foregroundStyle(.tint)
                    Text("Iceland").font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                    Text("48 PHOTOS · D800E · 24MM · f/8")
                        .font(Darkroom.mono(11)).tracking(0.6)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.clear, Darkroom.background], startPoint: .top, endPoint: .bottom)
                        .frame(height: 240)
                }
            }
            .clipped()
    }
}

struct DarkroomUtilities: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                readout
                rows("Library", trialLibraryRows)
                rows("Create", trialCreateRows)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Darkroom.background)
        .navigationTitle("Utilities")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") {}
            }
        }
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 0) {
                cell("Photos", "6")
                Rectangle().fill(Darkroom.hairline).frame(width: 1)
                cell("Cameras", "3").padding(.leading, 16)
                Rectangle().fill(Darkroom.hairline).frame(width: 1)
                cell("Lenses", "3").padding(.leading, 16)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Text("FOCAL LENGTH").font(Darkroom.mono(10, .medium)).tracking(1.4).foregroundStyle(.secondary)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(trialHistogram.enumerated()), id: \.offset) { index, value in
                        Rectangle()
                            .fill((8...10).contains(index) ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.22)))
                            .frame(height: 70 * value)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 70, alignment: .bottom)
                HStack {
                    Text("14MM")
                    Spacer()
                    Text("PEAK 24MM").foregroundStyle(.tint)
                    Spacer()
                    Text("200MM")
                }
                .font(Darkroom.mono(10))
                .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Darkroom.panel, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(Darkroom.hairline) }
    }

    private func cell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(Darkroom.mono(10, .medium)).tracking(1.4).foregroundStyle(.secondary)
            Text(value).font(Darkroom.mono(36, .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ title: String, _ items: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DarkroomLabel(text: title, trailing: String(format: "%02d", items.count))
            ForEach(items, id: \.1) { item in
                HStack(spacing: 14) {
                    Image(systemName: item.0).foregroundStyle(.secondary).frame(width: 24)
                    Text(item.1)
                    Spacer()
                    Text(item.2.uppercased()).font(Darkroom.mono(11)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .frame(minHeight: 52)
                .overlay(alignment: .bottom) { Rectangle().fill(Darkroom.hairline).frame(height: 1) }
            }
        }
    }
}

// MARK: - Editorial

private enum Editorial {
    static let paper = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.07, alpha: 1)
            : UIColor(red: 0.98, green: 0.976, blue: 0.965, alpha: 1)
    })

    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

private struct Kicker: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold)).tracking(1.6)
            .foregroundStyle(.secondary)
    }
}

private struct EditorialHeader: View {
    let kicker: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Kicker(kicker)
            Text(title).font(Editorial.serif(42, .semibold))
        }
    }
}

struct EditorialCollections: View {
    let photos: DesignTrialPhotos

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 44) {
                EditorialHeader(kicker: "Thursday, 5 December", title: "Collections")
                VStack(alignment: .leading, spacing: 10) {
                    TrialPhoto(asset: photos.asset(0)).aspectRatio(4 / 5, contentMode: .fit)
                    Kicker("On this day").padding(.top, 6)
                    Text("Iceland, 2016").font(Editorial.serif(32, .semibold))
                    Text("Ten years ago today, on the D800E at 24mm. Forty-eight photos.")
                        .font(Editorial.serif(18))
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Kicker("Albums")
                        Spacer()
                        Text("See All").font(.footnote.weight(.semibold)).foregroundStyle(.tint)
                    }
                    .padding(.bottom, 6)
                    ForEach(Array(trialAlbums.enumerated()), id: \.offset) { index, album in
                        HStack(spacing: 16) {
                            Text(String(format: "%02d", index + 1))
                                .font(Editorial.serif(15)).monospacedDigit().foregroundStyle(.tertiary)
                                .frame(width: 24, alignment: .leading)
                            TrialPhoto(asset: photos.asset(index + 1)).frame(width: 64, height: 64)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.0).font(Editorial.serif(22))
                                Text("\(album.1) photos").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .overlay(alignment: .top) { Divider() }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Kicker("Your gear")
                    Text("1,284").font(Editorial.serif(64, .semibold)).foregroundStyle(.tint)
                    Text("photos on the Nikon D800E — more than any other camera you own.")
                        .font(Editorial.serif(20))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 20)
                .overlay(alignment: .top) { Divider() }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Editorial.paper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Album", systemImage: "plus") {}
            }
        }
    }
}

struct EditorialUtilities: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 44) {
                EditorialHeader(kicker: "Your library", title: "Utilities")
                VStack(alignment: .leading, spacing: 18) {
                    (Text("6").foregroundStyle(.tint) + Text(" photos, taken on ")
                        + Text("3").foregroundStyle(.tint) + Text(" cameras with ")
                        + Text("3").foregroundStyle(.tint) + Text(" lenses. Most of them at ")
                        + Text("24mm").foregroundStyle(.tint) + Text("."))
                        .font(Editorial.serif(30))
                        .lineSpacing(2)
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(trialHistogram.enumerated()), id: \.offset) { index, value in
                            Rectangle()
                                .fill((8...10).contains(index) ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.18)))
                                .frame(height: 48 * value)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 48, alignment: .bottom)
                    HStack {
                        Text("14mm")
                        Spacer()
                        Text("200mm")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
                section("Library", trialLibraryRows)
                section("Create", trialCreateRows)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Editorial.paper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") {}
            }
        }
    }

    private func section(_ title: String, _ items: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Kicker(title).padding(.bottom, 6)
            ForEach(items, id: \.1) { item in
                HStack(alignment: .firstTextBaseline) {
                    Text(item.1).font(Editorial.serif(22))
                    Spacer()
                    Text(item.2).font(.footnote).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.footnote).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 14)
                .overlay(alignment: .top) { Divider() }
            }
        }
    }
}
#endif
