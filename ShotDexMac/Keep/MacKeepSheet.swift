import AppKit
import SwiftUI

/// File › Keep on This Mac… or the photo menu's row, on these photos.
struct MacKeepRequest: Identifiable {
    let id = UUID()
    let ids: [String]

    static var menuTitle: String {
        String(localized: "Keep on This Mac…", comment: "Mac menu: keep copies of drive or server photos on this Mac for offline use")
    }
}

/// Keep on This Mac (board `MAC_KeepOnMac`): asked once per keep — Viewing
/// Copies (the default) or Originals, with what each costs and what is free.
/// Photos in Photos Library or a folder on this Mac are already here: they
/// are left out, and the sheet says how many. Downloads then run in
/// Utilities › On This Mac; nothing long happens in the sheet.
struct MacKeepSheet: View {
    let request: MacKeepRequest
    let close: () -> Void

    @Environment(MacDependencies.self) private var dependencies
    /// The last choice, so someone who keeps Originals is not asked to pick them every time.
    @AppStorage("macKeepQuality") private var quality: KeepQuality = .viewingCopy
    @State private var selection: KeepSelection?
    @State private var estimate = KeepEstimate()
    @State private var freeSpace: Int64?
    /// Keeping drive or server photos after the free week (FS-27 §3.2).
    @State private var unlockRequest: UnlockRequest?

    private var bytes: Int64 { estimate.bytes(for: quality) }

    /// Short of room once the headroom is counted: Keep is off and says why.
    private var shortfall: Int64? { DeviceSpaceCheck.shortfall(for: bytes, free: freeSpace) }

    var body: some View {
        content
            .macUnlockSheet(item: $unlockRequest, access: dependencies.access)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep on This Mac", comment: "Mac Keep sheet title").font(.headline)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 14) {
                if let selection, selection.keepable.isEmpty {
                    nothingToKeep(selection)
                } else {
                    options
                    if let note = leftOutNote {
                        Label {
                            Text(note)
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    }
                    Text(footer)
                        .font(.system(size: 12))
                        .foregroundStyle(shortfall == nil ? Color.secondary : MacTheme.redText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)

            Divider()
            HStack(spacing: 12) {
                Spacer()
                Button(String(localized: "Cancel", comment: "Mac Keep sheet: close without keeping"), action: close)
                    .buttonStyle(MacPushButtonStyle(isDefault: false))
                    .keyboardShortcut(.cancelAction)
                if selection?.keepable.isEmpty != true {
                    Button(keepTitle, action: keep)
                        .buttonStyle(MacPushButtonStyle(isDefault: true, defaultWeight: .medium))
                        .keyboardShortcut(.defaultAction)
                        .disabled(selection == nil || shortfall != nil)
                        .accessibilityHint(shortfall == nil ? "" : footer)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
        }
        .frame(width: 520)
        .background(MacTheme.sheet)
        .task {
            let database = dependencies.database
            let ids = request.ids
            let read = await Task.detached(priority: .userInitiated) { () -> (KeepSelection, KeepEstimate) in
                let found = (try? KeepSelectionQueries(database: database).read(ids)) ?? KeepSelection()
                let estimate = (try? KeptStore(database: database).estimate(ids: found.keepable)) ?? KeepEstimate(photos: found.keepable.count)
                return (found, estimate)
            }.value
            selection = read.0
            estimate = read.1
            freeSpace = KeptFileStore.freeSpace()
        }
    }

    // MARK: Parts

    private var options: some View {
        VStack(spacing: 0) {
            row(.viewingCopy,
                title: String(localized: "Viewing Copies", comment: "Keep sheet option: smaller copies for looking at"),
                detail: String(localized: "Photos up to 2732 px · videos 1080p", comment: "Keep sheet: what a viewing copy is"))
            Divider().padding(.leading, 40)
            row(.original,
                title: String(localized: "Originals", comment: "Keep sheet option: the full files"),
                detail: String(localized: "Full files, RAW and 4K included", comment: "Keep sheet: what an original is"))
        }
        .background(MacTheme.content, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(MacTheme.separator))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Copy Quality", comment: "Keep sheet: VoiceOver name of the choice between Viewing Copies and Originals"))
    }

    private func row(_ value: KeepQuality, title: String, detail: String) -> some View {
        let isOn = quality == value
        return Button {
            quality = value
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(isOn ? MacTheme.accentFill : MacTheme.content)
                    Circle().strokeBorder(isOn ? Color.clear : MacTheme.checkboxStroke)
                    if isOn { Circle().fill(MacTheme.onAccentFill).frame(width: 6, height: 6) }
                }
                .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(sizeText(value))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail), \(sizeText(value))")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// "—" until the selection is read: never a size of 0 bytes.
    private func sizeText(_ value: KeepQuality) -> String {
        selection == nil ? "—" : Self.format(estimate.bytes(for: value))
    }

    /// Every photo picked is already here or already kept: no Keep button,
    /// and why.
    private func nothingToKeep(_ selection: KeepSelection) -> some View {
        Text(selection.alreadyKept > 0 && selection.alreadyLocal == 0
             ? String(localized: "The selected photos are already kept on this Mac. You can find them in Utilities › On This Mac.",
                      comment: "Mac Keep sheet: every selected photo is kept already")
             : String(localized: "The selected photos are already on this Mac, in Photos Library or a folder. Keep on This Mac is for photos on an external drive or a server.",
                      comment: "Mac Keep sheet: nothing in the selection is on a drive or server"))
            .font(.system(size: 13))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Words

    private var subtitle: String {
        guard let selection else { return String(localized: "Checking photos…", comment: "Mac Keep sheet subtitle while it reads") }
        let videos = selection.videoIds.count
        let photos = selection.keepable.count - videos
        var parts: [String] = []
        if selection.keepable.count < request.ids.count, !selection.keepable.isEmpty {
            parts.append(String(localized: "\(selection.keepable.count) of \(request.ids.count) items", comment: "Mac Keep sheet subtitle: how many of the selection it keeps"))
        } else {
            if photos > 0 { parts.append(String(AttributedString(localized: "^[\(photos) photo](inflect: true)", comment: "Mac Keep sheet subtitle: photo count").characters)) }
            if videos > 0 { parts.append(String(AttributedString(localized: "^[\(videos) video](inflect: true)", comment: "Mac Keep sheet subtitle: video count").characters)) }
        }
        if let name = selection.sourceName { parts.append(name) }
        return parts.joined(separator: " · ")
    }

    /// The photos left out, and why (Photos Library or a folder: on this Mac already).
    private var leftOutNote: String? {
        guard let selection else { return nil }
        var parts: [String] = []
        if selection.alreadyLocal > 0 {
            parts.append(String(AttributedString(localized: "Not included: ^[\(selection.alreadyLocal) item](inflect: true) already on this Mac, in Photos Library or a folder.",
                                                 comment: "Mac Keep sheet: items on this Mac already are skipped").characters))
        }
        if selection.alreadyKept > 0 {
            parts.append(String(AttributedString(localized: "Not included: ^[\(selection.alreadyKept) item](inflect: true) kept already.",
                                                 comment: "Mac Keep sheet: items kept already are skipped").characters))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private var keepTitle: String {
        let count = selection?.keepable.count ?? 0
        return count == 1
            ? String(localized: "Keep 1 Item", comment: "Keep sheet button for one photo or video")
            : String(localized: "Keep \(count) Items", comment: "Keep sheet button: start keeping this many photos and videos")
    }

    private var footer: String {
        if let shortfall {
            return String(localized: "Not enough space. Free up \(Self.format(shortfall)) on this Mac, or keep viewing copies.",
                          comment: "Mac Keep sheet footer when the disk is too full")
        }
        let free = freeSpace.map(Self.format) ?? "—"
        return String(localized: "Uses about \(Self.format(bytes)) of the \(free) free on this Mac. Kept copies open without their drive or server, and stay until you remove them in Utilities › On This Mac.",
                      comment: "Mac Keep sheet footer: the space it takes and what a kept copy is")
    }

    /// On a Mac every keepable photo is on a drive or a server
    /// (`KeepEligibility.isKeepableOnMac`): a download or a copy to this Mac
    /// (FS-27 §3.2). The Unlock sheet after the free week; bought, the keep
    /// goes on by itself.
    private func keep() {
        guard let selection, !selection.keepable.isEmpty, shortfall == nil else { NSSound.beep(); return }
        let ids = selection.keepable
        let queries = OpenCopyQueries(database: dependencies.database)
        Task {
            let kinds = await Task.detached(priority: .userInitiated) {
                (try? queries.openSourceKinds(photoIds: ids)) ?? []
            }.value
            guard let action = KeepEligibility.paidAction(openSourceKinds: kinds) else { return keepNow() }
            await dependencies.access.runPaid(action, subject: selection.sourceName, present: { unlockRequest = $0 }) { keepNow() }
        }
    }

    private func keepNow() {
        guard let selection, !selection.keepable.isEmpty, shortfall == nil else { NSSound.beep(); return }
        dependencies.keepRunner.keep(ids: selection.keepable, videoIds: selection.videoIds, quality: quality)
        let count = selection.keepable.count
        MacDependencies.showToast(count == 1
            ? String(localized: "Keeping 1 item. Progress is in On This Mac.", comment: "Mac toast after Keep on This Mac, one item")
            : String(localized: "Keeping \(count) items. Progress is in On This Mac.", comment: "Mac toast after Keep on This Mac"))
        close()
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
