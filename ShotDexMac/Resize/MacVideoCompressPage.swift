import AppKit
import Photos
import SwiftUI

/// Image › Compress Videos… (board `MAC_VideoCompress`, FS-24): the same
/// batch as on iOS — HEVC at constant quality, HDR kept, copies back into
/// Photos — as a page over the library like Resize: the list of videos on
/// the left, the options inspector of 300 on the right. Two files at once:
/// the Mac's encoder has the headroom HandBrake uses its workers for.
struct MacVideoCompressPage: View {
    @Bindable var batch: VideoCompressionBatch
    let close: () -> Void
    @Environment(MacDependencies.self) private var dependencies
    @State private var thumbnails: [String: NSImage] = [:]
    @State private var names: [String: String]
    @State private var asksStop = false
    @State private var unlockRequest: UnlockRequest?
    @State private var gateTask: Task<Void, Never>?
    /// Compare Videos, shown in place of the list (FS-24 §10, `mac-few-windows`).
    @State private var comparing: VideoCompareModel?

    init(batch: VideoCompressionBatch, names: [String: String] = [:], close: @escaping () -> Void) {
        self.batch = batch
        self.close = close
        _names = State(initialValue: names)
    }

    private func openCompare(at id: String) {
        guard batch.comparePairs.contains(where: { $0.id == id }) else { return }
        comparing = VideoCompareModel(batch: batch, startID: id, loader: Self.compareLoader(for: batch))
    }

    private static func compareLoader(for batch: VideoCompressionBatch) -> any VideoCompareLoading {
        #if DEBUG
        if batch.items.first?.id.hasPrefix("demo-vc:") == true { return DemoCompareLoader() }
        #endif
        return PhotoKitVideoCompareLoader()
    }

    static func makeBatch(ids: [String], photoLibrary: PhotoLibraryService) -> VideoCompressionBatch {
        let worker = PhotoKitVideoCompressionWorker(
            fetcher: PhotoKitOriginalFetcher(),
            delete: { ids in
                try await photoLibrary.deleteAssetsCheckingServer(PhotoLibraryService.fetchAssets(ids: ids))
            }
        )
        return VideoCompressionBatch(videoIDs: ids, worker: worker, maxConcurrent: 2)
    }

    var body: some View {
        if let comparing {
            MacVideoComparePage(model: comparing) {
                comparing.tearDown()
                self.comparing = nil
            }
        } else {
            list
        }
    }

    private var list: some View {
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(batch.items) { item in
                        row(item)
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(MacTheme.Editor.hairline).frame(width: 1)
            inspector
                .frame(width: 300)
                .background(MacTheme.Editor.inspector)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .tint(MacTheme.Editor.label)
        .macUnlockSheet(item: $unlockRequest, access: dependencies.access)
        .onDisappear { gateTask?.cancel() }
        .navigationTitle(VideoCompressionCopy.title(batch.items.count))
        .navigationSubtitle(VideoCompressionCopy.bytes(batch.sourceBytes))
        .toolbar { toolbar }
        .onExitCommand { if batch.phase != .running { close() } }
        // Quit asks while it compresses (FS-18.01 §5b).
        .onChange(of: batch.phase, initial: true) { _, phase in
            guard phase == .running else { return }
            let batch = batch
            dependencies.exports.hold(isVideo: true, stop: { batch.stop() }, until: { await batch.waitUntilFinished() })
        }
        .task {
            // Not in `init`: a view's init runs inside its parent's update,
            // and writing observed state there loops the graph.
            batch.names.merge(names) { current, _ in current }
            if batch.items.allSatisfy({ $0.source == nil }) { await batch.load() }
            await loadThumbnails()
            #if DEBUG
            // `-ShotDexSection videoCompare` (board `MAC_VideoCompare`): once the
            // quick demo run ends, Compare on the first file.
            if MacDemoLibrary.section == "videoCompare" {
                // The demo starts the run from the window, maybe after this.
                while batch.phase != .finished, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                if let first = batch.comparePairs.first { openCompare(at: first.id) }
            }
            #endif
        }
        // Any way out of the page (window closed, sidebar jump) ends the run:
        // a batch nobody can see or stop must not keep encoding.
        .onDisappear { if batch.phase == .running { batch.stop() } }
        .confirmationDialog(
            String(localized: "Stop compressing?", comment: "Compress Videos: confirm Stop"),
            isPresented: $asksStop
        ) {
            Button(VideoCompressionCopy.stop, role: .destructive) { batch.stop() }
            Button(String(localized: "Keep Going", comment: "Compress Videos: dismiss the Stop confirmation"), role: .cancel) {}
        } message: {
            Text(String(localized: "Videos already compressed stay saved.", comment: "Compress Videos: Stop confirmation message"))
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button(action: close) {
                Label(String(localized: "Back", comment: "Mac toolbar"), systemImage: "chevron.left")
            }
            .macKey(.back)
            .disabled(batch.phase == .running)
            .accessibilityIdentifier("videoCompress.back")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            switch batch.phase {
            case .setup:
                Button(String(localized: "Cancel", comment: "Mac Compress Videos toolbar: leave"), action: close)
                Button(VideoCompressionCopy.compress) {
                    // The output is a new file: needs ShotDex Unlock after the free week (FS-27 §3.2).
                    let batch = batch
                    gateTask = Task {
                        await dependencies.access.runPaid(.compressVideos, present: { unlockRequest = $0 }) {
                            // The page went while the purchase was read: nothing starts.
                            guard !Task.isCancelled else { return }
                            batch.start()
                        }
                    }
                }
                    .macKey(MacPageKey.commit)
                    .buttonStyle(MacPushButtonStyle(isDefault: true, isToolbarCommand: true))
                    .disabled(batch.items.allSatisfy { $0.source == nil })
                    .accessibilityIdentifier("videoCompress.go")
            case .running:
                Button(VideoCompressionCopy.stop) { asksStop = true }
                    .accessibilityIdentifier("videoCompress.stop")
            case .finished:
                Button(VideoCompressionCopy.done, action: close)
                    .macKey(MacPageKey.commit)
                    .buttonStyle(MacPushButtonStyle(isDefault: true, isToolbarCommand: true))
            }
        }
    }

    // MARK: Inspector

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch batch.phase {
            case .setup:
                group(VideoCompressionCopy.quality) {
                    Picker(VideoCompressionCopy.quality, selection: $batch.quality) {
                        ForEach(VideoCompressionQuality.allCases) { quality in
                            VStack(alignment: .leading) {
                                Text(VideoCompressionCopy.name(quality))
                                Text(VideoCompressionCopy.detail(quality))
                                    .font(.system(size: 11))
                                    .foregroundStyle(MacTheme.Editor.secondaryText)
                            }
                            .tag(quality)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                }
                group(VideoCompressionCopy.size) {
                    Picker(VideoCompressionCopy.size, selection: $batch.size) {
                        ForEach(VideoCompressionSize.allCases) { size in
                            Text(VideoCompressionCopy.name(size)).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Text(VideoCompressionCopy.estimate(before: batch.sourceBytes, after: batch.estimatedBytes))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.label)
            case .running:
                group(String(localized: "Progress", comment: "Mac Compress Videos inspector: section")) {
                    ProgressView(value: batch.overallProgress)
                    Text(VideoCompressionCopy.progress(batch.completedCount, of: batch.items.count))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(MacTheme.Editor.secondaryText)
                }
            case .finished:
                group(String(localized: "Finished", comment: "Mac Compress Videos inspector: section")) {
                    Text(VideoCompressionCopy.summary(done: batch.doneCount, saved: batch.savedBytes))
                        .font(.system(size: 13, weight: .semibold))
                    if let reason = batch.stopReason {
                        Text(reason).font(.system(size: 12)).foregroundStyle(.orange)
                    }
                    if let first = batch.comparePairs.first {
                        Button(VideoCompressionCopy.compareBeforeAfter) { openCompare(at: first.id) }
                            .accessibilityIdentifier("videoCompress.compare")
                    }
                    if batch.hasDeletedOriginals {
                        Text(VideoCompressionCopy.originalsDeleted)
                            .font(.system(size: 12))
                            .foregroundStyle(MacTheme.Editor.secondaryText)
                    } else if batch.doneCount > 0 {
                        Button(VideoCompressionCopy.deleteOriginals, role: .destructive) {
                            Task { await batch.deleteOriginals() }
                        }
                    }
                    if let error = batch.deleteError {
                        Text(error).font(.system(size: 12)).foregroundStyle(.orange)
                    }
                    if !batch.comparePairs.isEmpty {
                        Text(VideoCompressionCopy.summaryHintMac)
                            .font(.system(size: 11))
                            .foregroundStyle(MacTheme.Editor.secondaryText)
                    }
                }
            }
            Text(VideoCompressionCopy.note)
                .font(.system(size: 11))
                .foregroundStyle(MacTheme.Editor.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(MacTheme.Editor.secondaryText)
            content()
        }
    }

    // MARK: Rows

    private func row(_ item: VideoCompressionBatch.Item) -> some View {
        HStack(spacing: 12) {
            Group {
                if let image = thumbnails[item.id] {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    // Until PhotoKit answers (or for a video it cannot draw):
                    // a film glyph on a lifted ground, not an invisible box.
                    ZStack {
                        Color.white.opacity(0.08)
                        Image(systemName: "film")
                            .font(.system(size: 14))
                            .foregroundStyle(MacTheme.Editor.secondaryText)
                    }
                }
            }
            .frame(width: 64, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 3) {
                Text(names[item.id] ?? String(localized: "Video", comment: "Compress Videos: row name when the file name is unknown"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MacTheme.Editor.label)
                    .lineLimit(1)
                Text(detail(item))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(MacTheme.Editor.secondaryText)
                    .lineLimit(1)
                    .help(detail(item))
            }
            Spacer(minLength: 8)
            switch item.state {
            case .downloading(let value), .encoding(let value):
                ProgressView(value: value).frame(width: 120)
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            case .skipped:
                Image(systemName: "minus.circle.fill").foregroundStyle(MacTheme.Editor.secondaryText)
            case .saving:
                ProgressView().controlSize(.small)
            case .waiting, .stopped:
                EmptyView()
            }
        }
        .padding(8)
        .background(MacTheme.Editor.control, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture(count: 2) { openCompare(at: item.id) }
    }

    private func detail(_ item: VideoCompressionBatch.Item) -> String {
        if let line = VideoCompressionCopy.rowResult(item, pair: batch.comparePairs.first(where: { $0.id == item.id })) {
            return line
        }
        if case .waiting = item.state, let source = item.source {
            return VideoCompressionCopy.bytes(source.byteCount)
        }
        return VideoCompressionCopy.state(item.state)
    }

    private func loadThumbnails() async {
        let assets = PhotoLibraryService.fetchAssets(ids: batch.items.map(\.id))
        for asset in assets {
            let resources = PHAssetResource.assetResources(for: asset)
            names[asset.localIdentifier] = resources.first { $0.type == .video || $0.type == .fullSizeVideo }?.originalFilename
            batch.names[asset.localIdentifier] = names[asset.localIdentifier]
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true
            let id = asset.localIdentifier
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 128, height: 80), contentMode: .aspectFill, options: options
            ) { image, _ in
                Task { @MainActor in if let image { thumbnails[id] = image } }
            }
        }
    }
}

#if DEBUG
extension MacVideoCompressPage {
    nonisolated static let demoFiles: [(id: String, name: String, bytes: Int64, seconds: Double)] = [
        ("demo-vc:1", "IMG_4021.MOV", 1_200_000_000, 161),
        ("demo-vc:2", "MVI_0388.MP4", 3_400_000_000, 365),
        ("demo-vc:3", "IMG_4033.MOV", 612_000_000, 72),
        ("demo-vc:4", "MVI_0391.MP4", 2_100_000_000, 260),
        ("demo-vc:5", "IMG_4040.MOV", 248_000_000, 31),
    ]

    static var demoNames: [String: String] {
        Dictionary(uniqueKeysWithValues: demoFiles.map { ($0.id, $0.name) })
    }

    static func demoBatch() -> VideoCompressionBatch {
        VideoCompressionBatch(videoIDs: demoFiles.map(\.id), worker: DemoWorker(), maxConcurrent: 2)
    }

    /// Plays a batch for screenshots: sparse files stand in for the videos,
    /// so nothing is read from or written to Photos and no disk is used.
    struct DemoWorker: VideoCompressionWorking {
        func preflight(_ id: String) async -> VideoCompressionSource? {
            guard let file = MacVideoCompressPage.demoFiles.first(where: { $0.id == id }) else { return nil }
            return VideoCompressionSource(byteCount: file.bytes, duration: file.seconds,
                                          pixelSize: CGSize(width: 3840, height: 2160), frameRate: 30, hasAudio: true)
        }

        func fetchOriginal(_ id: String, to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
            let bytes = MacVideoCompressPage.demoFiles.first { $0.id == id }?.bytes ?? 1
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(bytes))
            try handle.close()
            progress(1)
        }

        func encode(_ source: URL, to output: URL, settings: VideoCompressionEncoder.Settings,
                    progress: @escaping @Sendable (Double) -> Void) async throws {
            // Done / Compare boards only need the end: a quick run.
            let fast = ["videoCompressDone", "videoCompare"].contains(MacDemoLibrary.section ?? "")
            for step in 1...60 {
                try await Task.sleep(for: .milliseconds(fast ? 15 : 500))
                progress(Double(step) / 60)
            }
            let bytes = (try FileManager.default.attributesOfItem(atPath: source.path)[.size] as? Int64) ?? 1
            FileManager.default.createFile(atPath: output.path, contents: nil)
            let handle = try FileHandle(forWritingTo: output)
            // The third file comes out no smaller: "Already compact", as on the board.
            let ratio = bytes == 612_000_000 ? 0.97 : 0.42
            try handle.truncate(atOffset: UInt64(Double(bytes) * ratio))
            try handle.close()
        }

        func save(_ file: URL, copying id: String) async throws -> String { "demo-saved:\(id)" }
        func freeBytes() -> Int64? { nil }
        func deleteOriginals(_ ids: [String]) async throws {}
    }
}
#endif
