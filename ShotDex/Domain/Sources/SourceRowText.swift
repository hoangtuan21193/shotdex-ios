import Foundation

/// The device a folder "on this device" lives on — what its badge names
/// (`On My iPhone`, `On My iPad`). The app reads it from the device and hands
/// it in; the Domain does not ask UIKit. The iPhone Duo is a phone.
enum SourceDevice: Equatable, Sendable, CaseIterable {
    case iPhone
    case iPad
    /// The iPhone/iPad app running on a Mac. The Mac app's own badge is
    /// `This Mac` (board `MAC_SettingsSources`).
    case mac

    /// From what the app reads off the device (`userInterfaceIdiom == .pad`,
    /// `isiOSAppOnMac`): a Mac wins over its iPad idiom; anything not an
    /// iPad — the Duo included — is a phone.
    init(isPad: Bool, runsOnMac: Bool) {
        self = runsOnMac ? .mac : isPad ? .iPad : .iPhone
    }
}

/// The words of one row in Settings › Sources and the Sources group
/// (FS-19.01b §1, boards `PH_SettingsSources`, `PH_Sources`, `IP_Settings`).
struct SourceRowText: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case photos
        case onDevice
        case iCloudDrive
        case drive
        case server(protocolName: String)
    }

    enum Status: Equatable, Sendable {
        case online
        case reading(done: Int, total: Int)
        case offline
        case needsAccess
        case passwordRejected
        /// The server answers, the connection's folder is gone (renamed or
        /// moved on the server).
        case folderMissing
    }

    let kind: Kind
    let status: Status
    let count: Int
    /// Photos access, for the Photos Library row.
    var photosAccess: String? = nil
    /// Photos access is limited, denied or not asked: the Photos row is
    /// grey-dotted like any source not fully there.
    var photosAccessIsFull = true
    var lastReadAt: Date? = nil
    /// After the free week without ShotDex Unlock (FS-27 §5 "Nguồn khi hết
    /// hạn"): the source is listed and browsable, nothing new is read.
    var isNotSyncing = false
    /// The device this app runs on, for the `.onDevice` badge.
    var device: SourceDevice = .iPhone

    /// `Not Syncing` — the words a tap on opens the Unlock sheet from.
    static let notSyncing = String(localized: "Not Syncing", comment: "Sources: the source is kept but not read until ShotDex Unlock is bought; tap opens the Unlock sheet")
    /// What VoiceOver reads for the `Not Syncing` capsule and lock.
    static let notSyncingSpoken = String(localized: "Not syncing. Requires ShotDex Unlock.", comment: "VoiceOver: a source held until ShotDex Unlock is bought")

    /// This row while paid work is held (`AccessState.holdsPaidWork`): a
    /// folder, drive or server source that is there says `Not Syncing`; the
    /// Photos Library keeps indexing (FS-27 §3.1), and a source that is away
    /// or needs the user keeps saying so — that is the more useful line.
    func holdingSync(_ holds: Bool) -> SourceRowText {
        var copy = self
        copy.isNotSyncing = holds && kind != .photos && status == .online
        return copy
    }

    /// What a folder on this device is called: the `.onDevice` badge, and
    /// the place of a Files folder on this device (`FilesFolderClient.describe`)
    /// — one word for one place, wherever it is shown.
    static func onDeviceName(_ device: SourceDevice) -> String {
        #if os(macOS)
        // The native Mac app's word (board `MAC_SettingsSources`); the iPad
        // app running on a Mac says `On My Mac`, as Files does there.
        String(localized: "This Mac", comment: "Mac Sources: badge of a folder on this Mac")
        #else
        switch device {
        case .iPhone: String(localized: "On My iPhone", comment: "Sources: badge of a folder on this device")
        case .iPad: String(localized: "On My iPad", comment: "Sources: badge of a folder on this iPad")
        case .mac: String(localized: "On My Mac", comment: "Sources: badge of a folder on this Mac, when the iPad app runs on a Mac")
        }
        #endif
    }

    /// The grey capsule after the name.
    var badge: String {
        switch kind {
        case .photos: String(localized: "Photos", comment: "Sources: badge of the Photos library row")
        case .onDevice: Self.onDeviceName(device)
        #if os(macOS)
        case .drive: String(localized: "External", comment: "Mac Sources: badge of an external drive")
        #endif
        case .iCloudDrive: String(localized: "iCloud Drive", comment: "Sources: badge of a folder in iCloud Drive")
        #if !os(macOS)
        case .drive: String(localized: "USB-C Drive", comment: "Sources: badge of an external drive")
        #endif
        case .server: String(localized: "Server", comment: "Sources: badge of a server source")
        }
    }

    /// The line under the name.
    func detail(now: Date = Date()) -> String {
        let items = String(localized: "\(count) items", comment: "Sources: how many photos and videos a source holds")
        if isNotSyncing {
            // A source added after the week has read nothing yet: "0 items"
            // would read as an empty folder.
            return count == 0 ? Self.notSyncing : "\(Self.notSyncing) · \(items)"
        }
        switch status {
        case .reading(let done, let total):
            return total > 0
                ? String(localized: "\(done) of \(total) read", comment: "Sources: a read in progress")
                : String(localized: "Reading… \(done) items so far", comment: "Sources: a read in progress, total not known yet")
        case .offline:
            return kind == .drive || kind == .onDevice || kind == .iCloudDrive
                ? String(localized: "Not connected · \(count) photos kept", comment: "Sources: an unplugged drive, its photos stay")
                : String(localized: "Not reachable · \(count) photos kept", comment: "Sources: a server that does not answer")
        case .needsAccess:
            #if os(macOS)
            return String(localized: "ShotDex needs permission to read this folder.", comment: "Mac Sources: a folder whose permission was lost")
            #else
            return String(localized: "Choose the folder again in Files to let ShotDex read it.", comment: "Sources: a folder whose permission was lost")
            #endif
        case .passwordRejected:
            return String(localized: "Password rejected", comment: "Sources: the server refused the saved password")
        case .folderMissing:
            return String(localized: "Folder not found on the server · \(count) photos kept",
                          comment: "Sources: the connection's folder was renamed or moved on the server; its photos stay")
        case .online:
            var parts: [String] = []
            if case .photos = kind, let photosAccess { parts.append(photosAccess) }
            if case .server(let name) = kind { parts.append(name) }
            parts.append(items)
            if let lastReadAt {
                let formatter = RelativeDateTimeFormatter()
                formatter.unitsStyle = .short
                // The formatter calls zero seconds — and a stamp a fraction
                // ahead of the clock — "in 0 sec."; a read that just ended
                // is a second ago.
                let ago = formatter.localizedString(for: min(lastReadAt, now.addingTimeInterval(-1)), relativeTo: now)
                parts.append(String(localized: "indexed \(ago)", comment: "Sources: when a source was last read, e.g. 'indexed 2 min ago'"))
            }
            return parts.joined(separator: " · ")
        }
    }

    /// Orange for a source the user has to act on.
    var needsAttention: Bool { status == .needsAccess || status == .passwordRejected || status == .folderMissing }

    /// The status dot: reading or there, grey when away or partly there,
    /// orange when the user has to act.
    enum Dot: Equatable, Sendable { case ok, away, attention }

    var dot: Dot {
        if needsAttention { return .attention }
        if status == .offline || isNotSyncing || (kind == .photos && !photosAccessIsFull) { return .away }
        return .ok
    }

    /// "Offline" capsule in the Sources group.
    var isOffline: Bool { status == .offline }

    /// What VoiceOver reads after a sidebar source row's name and count: its
    /// kind, then "offline" when it is not there ("External, offline") —
    /// FS-21.01b §4, AC-30. The capsule is drawn; this is the spoken half.
    var spokenStatus: String {
        if isNotSyncing {
            return String(localized: "\(badge). Not syncing. Requires ShotDex Unlock.", comment: "VoiceOver value of a sidebar source row held until ShotDex Unlock is bought; the argument is its kind")
        }
        guard isOffline else { return badge }
        return String(localized: "\(badge), offline", comment: "VoiceOver value of an iPad sidebar source row that is not connected; the argument is its kind")
    }
}
