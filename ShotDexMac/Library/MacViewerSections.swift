import Accelerate
import MapKit
import Photos
import ShotDexKit
import SwiftUI

/// The open photo's histogram (board `MAC_Viewer`): red, green and blue as
/// soft overlapping areas, read from a 256px rendition off the main actor.
struct MacViewerHistogram: View {
    let photoId: String
    var picture: ((String) -> CGImage?)?
    @Environment(MacDependencies.self) private var dependencies
    @State private var bins: HistogramBins?

    var body: some View {
        Canvas { context, size in
            guard let bins else { return }
            // The system's red, green and blue at 0.40, and the luminance as a line (board).
            for (channel, color) in [(bins.blue, Color(nsColor: .systemBlue)),
                                     (bins.green, Color(nsColor: .systemGreen)),
                                     (bins.red, Color(nsColor: .systemRed))] {
                context.fill(Self.area(channel, peak: bins.peak, in: size), with: .color(color.opacity(0.40)))
            }
            let luma = zip(zip(bins.red, bins.green), bins.blue).map { ($0.0 + $0.1 + $1) / 3 }
            context.stroke(Self.area(luma, peak: bins.peak, in: size), with: .style(.secondary), lineWidth: 1)
        }
        .frame(height: 56)
        .background(MacTheme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Histogram", comment: "Mac viewer inspector section"))
        .accessibilityValue(bins.map(HistogramBins.spoken) ?? "")
        // Again once the file has come down from the cloud (empty until then, board).
        .task(id: "\(photoId)-\(dependencies.cloudDownloads.finished.contains(photoId))-\(dependencies.rotations.drawKey(of: photoId))") { await load() }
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

    private func load() async {
        // Never the last photo's shape under this one.
        bins = nil
        let image: CGImage?
        if let picture {
            #if DEBUG
            if MacDemoLibrary.cloudFile(for: photoId) != nil, !dependencies.cloudDownloads.finished.contains(photoId) { return }
            #endif
            image = picture(photoId)
        } else {
            image = await MacViewerThumbnail.load(photoId, side: 256, dependencies: dependencies)
        }
        guard !Task.isCancelled, let image else { return }
        let computed = await Task.detached(priority: .utility) { HistogramBins(image) }.value
        guard !Task.isCancelled else { return }
        bins = computed
    }
}


/// The PhotoKit request a cancellation handler cancels, and the
/// continuation it must still resume: PhotoKit need not call back after a
/// cancel. Main actor only.
@MainActor
final class MacRequestBox {
    var id: PHImageRequestID?
    var continuation: CheckedContinuation<CGImage?, Never>?

    func resume(_ image: CGImage?) {
        continuation?.resume(returning: image)
        continuation = nil
    }
}

/// A small rendition of a photo: PhotoKit, else its file; nil when neither.
enum MacViewerThumbnail {
    @MainActor
    static func load(_ id: String, side: CGFloat, dependencies: MacDependencies) async -> CGImage? {
        if let asset = await Task.detached(priority: .utility, operation: { PhotoLibraryService.fetchAssets(ids: [id]).first }).value {
            guard !Task.isCancelled else { return nil }
            // A step away cancels the request and ends the wait, whether or not PhotoKit answers.
            let request = MacRequestBox()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    request.continuation = continuation
                    request.id = dependencies.photoLibrary.requestThumbnail(for: asset, targetSize: CGSize(width: side, height: side),
                                                                            contentMode: .aspectFit, allowNetwork: false) { result, delivery in
                        // The degraded preview first, then the real one: only the real one counts.
                        guard result == nil || !delivery.isDegraded else { return }
                        request.resume(result?.cgImage)
                    }
                }
            } onCancel: {
                Task { @MainActor in
                    if let id = request.id { dependencies.photoLibrary.cancelThumbnailRequest(id) }
                    request.resume(nil)
                }
            }
        }
        // A folder photo's file — not one only in the cloud: reading that would download it.
        guard let file = await MacPhotoFiles.resolve(id, dependencies: dependencies), !file.isPlaceholder,
              !Task.isCancelled else { return nil }
        let url = file.url
        return await Task.detached(priority: .utility) { MacViewerPhoto.read(url, maxPixel: Int(side)) }.value
    }
}

/// Caption and Keywords (board): the caption saved as you type, a moment
/// after the last key and at once when the photo changes; keyword chips
/// with ×, and + Add Keyword turning into a field.
struct MacViewerCaptionKeywords: View {
    let photoId: String
    let info: PhotoInfoQueries.Info
    /// `info` is this photo's (not the last one's, still shown while it loads).
    var isCurrent = true
    /// A write landed: the inspector reads the photo again.
    var changed: () -> Void
    @Environment(MacDependencies.self) private var dependencies
    @State private var caption = ""
    @State private var savedCaption = ""
    @State private var loadedFor: String?
    @State private var pendingSave: Task<Void, Never>?
    @State private var keyword = ""
    @State private var addsKeyword = false
    @State private var failure: String?
    /// "Saved" for a moment after a write lands on the photo on screen.
    @State private var showsSaved = false
    /// Writes run one after another, so the last text typed is the one kept (as Get Info).
    @State private var lastWrite: Task<Void, Never>?
    @FocusState private var keywordFocused: Bool

    private var canWrite: Bool {
        #if DEBUG
        if MacDemoLibrary.isOn { return true }
        #endif
        return info.hasFileCopy || dependencies.captionKeywords != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(String(localized: "Add a Caption", comment: "Mac viewer: caption placeholder"), text: $caption, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(MacTheme.content, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(MacTheme.separator))
                .disabled(!canWrite || !isCurrent)
                .accessibilityLabel(String(localized: "Caption", comment: "Mac Get Info: field"))
                .onChange(of: caption) { _, text in scheduleSave(text) }
                .onSubmit { flush() }
                // Esc saves and hands ← → back to the viewer.
                .onExitCommand {
                    flush()
                    NotificationCenter.default.post(name: .macViewerTakeKeys, object: nil)
                }
            MacFlowLayout(spacing: 6) {
                ForEach(info.keywords, id: \.self) { name in
                    MacKeywordChip(name: name, count: 1, total: 1, removeFromAll: {
                        let id = photoId
                        if canWrite { run(id) { await $0.remove(name, from: [id]) } }
                    })
                }
                if addsKeyword {
                    TextField(String(localized: "Keyword", comment: "Mac viewer: new keyword field"), text: $keyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 8)
                        .frame(width: 120, height: 22)
                        .background(MacTheme.content, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(MacTheme.separator))
                        .focused($keywordFocused)
                        .accessibilityLabel(String(localized: "Add Keyword", comment: "Mac Get Info: keyword field"))
                        .onSubmit { addKeyword() }
                        .onExitCommand { keyword = ""; addsKeyword = false }
                } else if canWrite {
                    Button { addsKeyword = true; keywordFocused = true } label: {
                        // 22 tall like the chips beside it; the plus in amber (board).
                        HStack(spacing: 4) {
                            Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(MacTheme.accent)
                            Text("Add Keyword", comment: "Mac Get Info: keyword field").font(.system(size: 12))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .overlay(Capsule().strokeBorder(MacTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .contentShape(Capsule())
                    }
                    .accessibilityLabel(String(localized: "Add Keyword", comment: "Mac Get Info: keyword field"))
                    .buttonStyle(.plain)
                }
            }
            if let failure {
                Text(failure).font(.system(size: 11)).foregroundStyle(MacTheme.redText)
            } else if showsSaved {
                Text("Saved", comment: "Mac viewer: the caption or keyword was written").font(.system(size: 11)).foregroundStyle(.secondary)
                    .transition(.opacity)
            } else if !canWrite {
                Text("Caption and keywords of photos in Photos can be changed from ShotDex on macOS 27 or later.",
                     comment: "Mac Get Info: Photos not writable here")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .onAppear { adopt() }
        .onChange(of: photoId) { old, _ in
            // Leaving a photo saves what was typed on it (a keyword too), then reads the next.
            flush(for: old)
            commitKeyword(for: old)
            loadedFor = nil
            adopt()
        }
        .onChange(of: isCurrent) { adopt() }
        .onChange(of: info.caption) { adopt(force: false) }
        .onDisappear { flush() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in flush() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in flush() }
    }

    /// A keyword typed but not returned goes in when the photo is left.
    private func commitKeyword(for id: String) {
        let text = keyword, wasAdding = addsKeyword
        keyword = ""
        addsKeyword = false
        guard wasAdding, !KeywordInput.split(text).isEmpty else { return }
        addKeyword(text, to: id)
    }

    private func adopt(force: Bool = true) {
        // Never the last photo's caption under this photo's id.
        guard isCurrent else { return }
        let text = info.caption ?? ""
        // A reload while typing keeps the typed words.
        guard force || loadedFor != photoId || caption == savedCaption else { return }
        loadedFor = photoId
        caption = text
        savedCaption = text
        keyword = ""
        addsKeyword = false
        failure = nil
    }

    private func scheduleSave(_ text: String) {
        guard loadedFor == photoId, text != savedCaption else { return }
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            flush()
        }
    }

    private func flush(for id: String? = nil) {
        pendingSave?.cancel()
        pendingSave = nil
        let target = id ?? photoId
        guard loadedFor == target, caption != savedCaption else { return }
        let text = caption
        savedCaption = text
        run(target) { await $0.setCaption(text, for: target) }
    }

    private func addKeyword() {
        let text = keyword
        keyword = ""
        addsKeyword = false
        addKeyword(text, to: photoId)
    }

    private func addKeyword(_ text: String, to id: String) {
        guard !KeywordInput.split(text).isEmpty else { return }
        let suggestions = dependencies.filterSuggestions
        run(id) { editor in
            let catalog = await suggestions.load().keywords
            var outcome = MacKeywordEditor.Outcome.done
            for keyword in KeywordInput.keywords(from: text, existing: KeywordInput.spellings(catalog)) {
                outcome = outcome.combined(with: await editor.add(keyword, to: [id]))
            }
            return outcome
        }
    }

    private func run(_ id: String? = nil, _ write: @escaping @MainActor (MacKeywordEditor) async -> MacKeywordEditor.Outcome) {
        let editor = MacKeywordEditor(database: dependencies.database, captionKeywords: dependencies.captionKeywords,
                                      sidecarQueue: dependencies.sidecarQueue, filterSuggestions: dependencies.filterSuggestions)
        let target = id ?? photoId
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            let outcome = await write(editor)
            // A write that failed after its photo was left still says so; the
            // rest is said and re-read only for the photo on screen (state read now).
            guard target == loadedFor else {
                if outcome != .done {
                    failure = String(localized: "The last photo’s caption or keyword couldn’t be saved.", comment: "Mac viewer: a write for the photo just left failed")
                }
                return
            }
            switch outcome {
            case .done:
                failure = nil
                withAnimation { showsSaved = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation { showsSaved = false }
                }
            case .skipped: failure = String(localized: "Photos didn’t take the change — it may not allow changes to this photo.", comment: "Mac Get Info: a Photos write skipped")
            case .failed: failure = String(localized: "The change couldn’t be saved.", comment: "Mac Get Info: a write failed")
            }
            changed()
        }
    }
}

/// Where the edits the viewer names are; nil shows no Edits section.
struct MacViewerEditState: Equatable {
    /// A recipe here, over a file that is never written.
    var inShotDex: Bool
    /// An edit saved into the Photos library, ShotDex's or another app's.
    var inPhotos: Bool

    /// A recipe of a Photos-only picture is the editor's unfinished draft,
    /// not an edit anyone sees: it does not count.
    init?(_ edits: PhotoReverter.Edits, keepsRecipe: Bool) {
        inShotDex = edits.inShotDex && keepsRecipe
        inPhotos = edits.inPhotos
        guard inShotDex || inPhotos else { return nil }
    }
}

/// Edits (board): a photo edited in ShotDex, or in the Photos library, with
/// Revert to Original (asks first) and, for a recipe here, Copy Edits.
/// Nothing for a photo as it came.
struct MacViewerEdits: View {
    let photoId: String
    let menu: MacPhotoMenu?
    /// Bumped by the inspector when the photo changed elsewhere: read again.
    var reloads = 0
    /// The recipe store holds edits of file copies; a Photos item keeps its own in Photos.
    let hasFileCopy: Bool
    @Environment(MacDependencies.self) private var dependencies
    @State private var edits = PhotoReverter.Edits()
    @State private var recipe: PhotoEditRecipe?
    @State private var loadedFor: String?
    /// Why the last revert or paste did not go.
    @State private var failure: String?
    /// "Reverted to original" where the section was, until the photo changes.
    @State private var reverted = false
    @State private var asksRevert = false
    @State private var copied = false
    @State private var unlockRequest: UnlockRequest?

    private var state: MacViewerEditState? {
        loadedFor == photoId ? MacViewerEditState(edits, keepsRecipe: keepsRecipe) : nil
    }

    var body: some View {
        // A VStack, not a Group: an empty Group is no view, and its .task never runs.
        VStack(spacing: 0) {
            if let state {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Edits", comment: "Mac viewer inspector section")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        Circle().fill(MacTheme.accent).frame(width: 7, height: 7)
                        // Photos does not say which app made its edit: not ours to claim.
                        Text(state.inShotDex
                             ? String(localized: "Edited in ShotDex", comment: "Mac viewer: a photo with a ShotDex edit")
                             : String(localized: "Edited", comment: "Mac viewer: a Photos library photo with an edit, made in any app"))
                            .font(.system(size: 13))
                    }
                    Text(state.inPhotos
                         ? String(localized: "Saved in Photos · original kept", comment: "Mac viewer: the edit is in the Photos library, which keeps the original")
                         : String(localized: "Saved automatically · image file never edited", comment: "Mac viewer: ShotDex edits are a recipe beside the file"))
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 14)
                    // Push buttons 28 on `fill` with label words (board, MAC_STYLE).
                    HStack(spacing: 8) {
                        Button(String(localized: "Revert to Original", comment: "Mac viewer: drop the ShotDex edit")) { asksRevert = true }
                            .disabled(menu == nil || dependencies.photoReverter.isBusy)
                        if state.inShotDex, let recipe {
                            Button(copied ? String(localized: "Copied", comment: "Mac viewer: the edits are on the clipboard")
                                          : String(localized: "Copy Edits", comment: "Mac viewer: copy the look to paste on other photos")) {
                                dependencies.editClipboard.copy(from: recipe)
                                copied = true
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    copied = false
                                }
                            }
                        }
                    }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    failureText
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Divider() }
            } else if reverted, loadedFor == photoId {
                Text("Reverted to original", comment: "Mac viewer: Revert to Original finished")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if loadedFor == photoId, keepsRecipe, !edits.inShotDex, dependencies.editClipboard.hasContent {
                VStack(alignment: .leading, spacing: 8) {
                    // Copied from another photo: where the copy goes.
                    Button(String(localized: "Paste Edits", comment: "Mac viewer: lay the copied look on this photo")) {
                        // Saved straight into the photo: needs ShotDex Unlock after the free week (FS-27 §3.2).
                        Task { await dependencies.access.runPaid(.pasteEdits, present: { unlockRequest = $0 }) { paste() } }
                    }
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    if state == nil { failureText }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Divider() }
            }
        }
        .macUnlockSheet(item: $unlockRequest, access: dependencies.access)
        // Again when Rotate or a revert changed the photo under the inspector.
        .task(id: "\(photoId)-\(reloads)-\(dependencies.rotations.drawKey(of: photoId))") {
            let id = photoId, store = PhotoRecipeStore(database: dependencies.database)
            if loadedFor != id {
                copied = false
                reverted = false
                failure = nil
            }
            let found = await dependencies.photoReverter.edits(of: id)
            let read = found.inShotDex ? await Task.detached(priority: .utility) { try? store.recipe(photoId: id) }.value : nil
            guard !Task.isCancelled else { return }
            (edits, recipe, loadedFor) = (found, read, id)
            if found.isEdited { reverted = false }
        }
        .confirmationDialog(String(localized: "Revert to the Original?", comment: "Mac viewer: Revert to Original confirmation title"),
                            isPresented: $asksRevert) {
            Button(String(localized: "Revert to Original", comment: "Mac viewer: drop the ShotDex edit"), role: .destructive) { revert() }
            Button(String(localized: "Cancel", comment: "Mac sheet: cancel"), role: .cancel) {}
        } message: {
            if edits.inPhotos {
                Text("This throws away every edit saved to this photo, including edits made in Photos. This can’t be undone.",
                     comment: "Mac viewer: what Revert to Original does to a Photos library photo")
            } else {
                Text("This throws away every edit saved to this photo. This can’t be undone. The image file itself was never changed.",
                     comment: "Mac viewer: what Revert to Original does to a folder photo")
            }
        }
    }

    @ViewBuilder private var failureText: some View {
        if let failure {
            Text(failure)
                .font(.system(size: 11)).foregroundStyle(MacTheme.redText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The demo's photos have no copies and keep recipes, except where they stand in for Photos pictures.
    private var keepsRecipe: Bool {
        #if DEBUG
        if MacDemoLibrary.isOn { return MacDemoLibrary.section != "editPhotos" }
        #endif
        return hasFileCopy
    }

    private func revert() {
        guard let rotator = menu?.rotator else { return }
        let id = photoId
        failure = nil
        Task {
            let outcome = await rotator.revert(id)
            guard id == loadedFor else { return }
            switch outcome {
            case .reverted:
                (edits, recipe) = (PhotoReverter.Edits(), nil)
                reverted = true
            case .cancelled:
                break
            case .failed(let reason):
                failure = String(localized: "Couldn’t revert. \(reason)", comment: "Mac viewer: Revert to Original failed; the reason, a full sentence")
            }
        }
    }

    /// The copied look over this photo's recipe (its crop and layers kept), saved like an edit.
    private func paste() {
        let store = PhotoRecipeStore(database: dependencies.database), id = photoId
        let save = MacEditSave(database: dependencies.database, sidecars: dependencies.sidecarQueue)
        let clipboard = dependencies.editClipboard
        failure = nil
        Task {
            let current = await Task.detached(priority: .userInitiated) { (try? store.recipe(photoId: id)) ?? .identity }.value
            let pasted = clipboard.paste(onto: current)
            let ok = await save.write(pasted, photoId: id)
            guard id == loadedFor else { return }
            if ok {
                recipe = pasted
                edits.inShotDex = !pasted.isIdentity
                reverted = false
            } else {
                failure = String(localized: "Couldn’t paste the edits. Try again.", comment: "Mac viewer: Paste Edits failed")
            }
        }
    }
}

/// Location (board): a small map with the pin, the place's name and its
/// coordinates; ↗ opens Maps there.
struct MacViewerLocation: View {
    let coordinate: CLLocationCoordinate2D
    let place: MacInfoText.Place

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1_500, longitudinalMeters: 1_500)),
                interactionModes: []) {
                Marker("", coordinate: coordinate).tint(MacTheme.accent)
            }
            .frame(height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            // The map is the bigger target for the same thing as ↗.
            .contentShape(Rectangle())
            .onTapGesture { Self.showOnMap(coordinate, name: place.name) }
            .accessibilityHidden(true)
            if let name = place.name { Text(name).font(.system(size: 13)) }
            if let coordinates = place.coordinates {
                Text(coordinates).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit().textSelection(.enabled)
            }
        }
    }

    /// Maps at the pin, named after the place when it has one.
    static func showOnMap(_ coordinate: CLLocationCoordinate2D, name: String?) {
        var components = URLComponents(string: "maps://")
        components?.queryItems = [URLQueryItem(name: "ll", value: "\(coordinate.latitude),\(coordinate.longitude)"),
                                  URLQueryItem(name: "q", value: name ?? String(localized: "Photo", comment: "Mac viewer: Maps pin name for a photo"))]
        if let url = components?.url { NSWorkspace.shared.open(url) }
    }
}

extension Notification.Name {
    /// A field in the viewer's inspector let go of the keyboard: ← → and the
    /// mark keys belong to the viewer again.
    static let macViewerTakeKeys = Notification.Name("macViewerTakeKeys")
}
