import AppKit
import SwiftUI

/// One running job at the sidebar's foot (FS-18.04 §3, AC-71; boards
/// `MAC_SourceIndexing`, `MAC_ServerUpload`, `MAC_IngestProgress`,
/// `MAC_CommonPhotosRun`): a 44pt rounded box on the fill — a line of
/// 11pt words over a 4pt bar. Several stack, 8pt apart
/// (`SidebarFootStack`); each job builds its own header and keeps its own
/// click.
struct MacFootFrame<Header: View, Bar: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var bar: Bar

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { header }
                .font(.system(size: 11))
                .monospacedDigit()
            bar
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .background(MacTheme.fill, in: RoundedRectangle(cornerRadius: 10))
        // The sidebar list scrolls under the foot: an opaque base under the fill.
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// The sidebar's material, behind the foot's stack: the same vibrant ground
/// as the rows, so a row scrolled under the foot is covered, not shown
/// through the idle line or the gaps between frames.
struct MacSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The frame's bar: how far, or an indeterminate one before a total is known.
struct MacFootBar: View {
    let fraction: Double?

    var body: some View {
        if let fraction {
            MacProgressBar(fraction: fraction).accessibilityHidden(true)
        } else {
            ProgressView().progressViewStyle(.linear).tint(MacTheme.accent).controlSize(.mini)
                .frame(height: 4)
                .accessibilityHidden(true)
        }
    }
}

/// "Indexing 12,400 of 55,231" and its percentage over a bar; "Preparing to
/// index…" before the run has counted. A click opens Settings › Sources,
/// where the index has its detail (FS-18.04 §3).
struct MacIndexFoot: View {
    let library: LibraryModel
    @Environment(\.openSettings) private var openSettings

    private var state: IndexStatusLine.State {
        #if DEBUG
        if let preview = MacSidebarFootPreview.indexState { return preview }
        #endif
        guard let progress = library.indexProgress, progress.total > 0 else { return .preparing }
        return .indexing(processed: progress.processed, total: progress.total)
    }

    var body: some View {
        let state = state
        let title = IndexStatusLine.title(state, counts: .init(photos: 0, videos: 0))
        let fraction = IndexStatusLine.fraction(state)
        Button {
            MacSettingsPane.pending = .sources
            NotificationCenter.default.post(name: .macSettingsShowPane, object: MacSettingsPane.sources.rawValue)
            openSettings()
        } label: {
            MacFootFrame {
                Text(title).foregroundStyle(.primary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                if let fraction {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(.secondary)
                }
            } bar: {
                MacFootBar(fraction: fraction)
            }
        }
        .buttonStyle(.plain)
        .help(String(localized: "Show the index in Settings", comment: "Mac sidebar foot: index tooltip, opens Settings › Sources"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isButton, .updatesFrequently])
        .accessibilityIdentifier("sidebar.indexFoot")
    }
}

/// "+2 more" over the frames when more jobs run than fit; Activity lists them all.
struct MacFootMoreLine: View {
    let count: Int

    var body: some View {
        Button {
            MacWindowRequest.showsActivity = true
            NotificationCenter.default.post(name: .macShowActivity, object: nil)
        } label: {
            HStack {
                Text("+\(count) more", comment: "Mac sidebar foot: jobs running beyond the frames shown; opens Activity")
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .help(String(localized: "Show every job in Activity", comment: "Mac sidebar foot: tooltip of the +N more line"))
        .accessibilityLabel(String(localized: "\(count) more jobs running", comment: "Mac sidebar foot: VoiceOver for the +N more line"))
        .accessibilityIdentifier("sidebar.footMore")
    }
}

#if DEBUG
/// `-ShotDexFootPreview index,upload,commonPhotos`: the foot as if those
/// jobs ran, with the boards' words — for screenshots of the demo library,
/// where nothing really runs. Job names as in `SidebarFootStack.Job`.
enum MacSidebarFootPreview {
    static let jobs: Set<SidebarFootStack.Job>? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ShotDexFootPreview"), index + 1 < arguments.count else { return nil }
        let names = arguments[index + 1].split(separator: ",").map { String($0) }
        return Set(SidebarFootStack.Job.allCases.filter { names.contains("\($0)") })
    }()

    static var indexState: IndexStatusLine.State? {
        jobs?.contains(.index) == true ? .indexing(processed: 1_240, total: 3_812) : nil
    }

    /// A stand-in frame for a job the demo cannot run, drawn like the real one.
    struct Frame: View {
        let job: SidebarFootStack.Job

        var body: some View {
            switch job {
            case .index:
                EmptyView()
            case .sourceRead:
                plain("Reading Client Shoots 2026", "61%", 0.61)
            case .onServer:
                plain("Checking On Server", "38%", 0.38)
            case .upload:
                plain("Uploading to NAS Home", "42%", 0.42)
            case .cardImport:
                plain("Importing from EOS_DIGITAL", "51%", 0.51)
            case .photosCopy:
                MacFootFrame {
                    Text(verbatim: "Copying to Photos").lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(-1)
                    Text(verbatim: "12 of 40").foregroundStyle(.secondary).fixedSize()
                    Button {} label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary).fixedSize()
                } bar: {
                    MacFootBar(fraction: 0.3)
                }
            case .commonPhotos:
                MacFootFrame {
                    Text(verbatim: "Common").lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(-1)
                    Text(verbatim: "Paused").foregroundStyle(MacTheme.orangeText).fixedSize()
                    Button(String(localized: "Resume", comment: "Mac sidebar foot: continue an interrupted common-photos run")) {}
                        .buttonStyle(.borderless).foregroundStyle(MacTheme.accent).fontWeight(.semibold).fixedSize()
                    Button {} label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary).fixedSize()
                } bar: {
                    MacFootBar(fraction: 0.43)
                }
            }
        }

        private func plain(_ title: String, _ state: String, _ fraction: Double) -> some View {
            MacFootFrame {
                Text(verbatim: title).lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: state).foregroundStyle(.secondary)
            } bar: {
                MacFootBar(fraction: fraction)
            }
        }
    }
}
#endif
