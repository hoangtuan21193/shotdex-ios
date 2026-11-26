import Foundation
import Testing
@testable import ShotDex

/// The words and dot of a Sources row (FS-19.01b §1, board `PH_SettingsSources`).
@Suite struct SourceRowTextTests {
    @Test func rowsReadAsTheBoardDraws() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let japan = SourceRowText(kind: .onDevice, status: .online, count: 4_118, lastReadAt: now.addingTimeInterval(-120))
        #expect(japan.badge == "On My iPhone")
        #expect(japan.detail(now: now).hasPrefix("4,118 items · indexed 2 min"))
        #expect(japan.dot == .ok)

        let t7 = SourceRowText(kind: .drive, status: .offline, count: 26_107)
        #expect(t7.badge == "USB-C Drive")
        #expect(t7.detail(now: now) == "Not connected · 26,107 photos kept")
        #expect(t7.dot == .away && t7.isOffline)

        let client = SourceRowText(kind: .iCloudDrive, status: .needsAccess, count: 10)
        #expect(client.detail(now: now) == "Choose the folder again in Files to let ShotDex read it.")
        #expect(client.dot == .attention)

        let nas = SourceRowText(kind: .server(protocolName: "SMB"), status: .online, count: 1_102)
        #expect(nas.detail(now: now) == "SMB · 1,102 items")
        #expect(SourceRowText(kind: .server(protocolName: "SMB"), status: .offline, count: 3).detail(now: now) == "Not reachable · 3 photos kept")

        let photos = SourceRowText(kind: .photos, status: .online, count: 0, photosAccess: "Denied", photosAccessIsFull: false)
        #expect(photos.detail(now: now) == "Denied · 0 items")
        #expect(photos.dot == .away)
        #expect(SourceRowText(kind: .onDevice, status: .reading(done: 12, total: 0), count: 12).detail(now: now) == "Reading… 12 items so far")
    }

    /// FS-21 AC-30 (plan task 58): VoiceOver on an unplugged drive's sidebar
    /// row hears its kind and "offline"; a source that is there, its kind only.
    @Test func offlineSourceSaysOfflineToVoiceOver() {
        #expect(SourceRowText(kind: .drive, status: .offline, count: 26_107).spokenStatus == "USB-C Drive, offline")
        #expect(SourceRowText(kind: .server(protocolName: "SMB"), status: .offline, count: 3).spokenStatus == "Server, offline")
        #expect(SourceRowText(kind: .drive, status: .online, count: 26_107).spokenStatus == "USB-C Drive")
        #expect(SourceRowText(kind: .onDevice, status: .needsAccess, count: 1).spokenStatus == "On My iPhone")
    }

    /// Row 29g3: a folder on the device names the device it is on — the iPad
    /// said `On My iPhone`. Every device kind, so a new one cannot fall back
    /// to the phone's word; the Duo is a phone. Spoken too (iPad sidebar).
    @Test func onDeviceBadgeNamesTheDevice() {
        let expected: [SourceDevice: String] = [.iPhone: "On My iPhone", .iPad: "On My iPad", .mac: "On My Mac"]
        for device in SourceDevice.allCases {
            let folder = SourceRowText(kind: .onDevice, status: .online, count: 4, device: device)
            #expect(folder.badge == expected[device], "\(device)")
            #expect(folder.spokenStatus == expected[device], "\(device)")
            #expect(SourceRowText(kind: .onDevice, status: .offline, count: 4, device: device).spokenStatus
                    == "\(expected[device] ?? "?"), offline", "\(device)")
            // Only a folder on the device names it.
            #expect(SourceRowText(kind: .drive, status: .online, count: 4, device: device).badge == "USB-C Drive")
            #expect(SourceRowText(kind: .iCloudDrive, status: .online, count: 4, device: device).badge == "iCloud Drive")
        }
        let badges = SourceDevice.allCases.map { SourceRowText(kind: .onDevice, status: .online, count: 1, device: $0).badge }
        #expect(Set(badges).count == SourceDevice.allCases.count, "two devices share a badge: \(badges)")
    }

    /// What the app reads off the device picks the badge's device: an iPad
    /// is an iPad, the iPhone and the Duo (not `.pad`) are phones, and the
    /// iPad app on a Mac is a Mac whatever idiom it reports.
    @Test func deviceComesFromIdiomAndMac() {
        #expect(SourceDevice(isPad: true, runsOnMac: false) == .iPad)
        #expect(SourceDevice(isPad: false, runsOnMac: false) == .iPhone)
        #expect(SourceDevice(isPad: true, runsOnMac: true) == .mac)
        #expect(SourceDevice(isPad: false, runsOnMac: true) == .mac)
    }

    /// Held for ShotDex Unlock, the row keeps naming its device (VoiceOver
    /// on the iPad sidebar reads the badge first).
    @Test func notSyncingKeepsTheDevice() {
        let row = SourceRowText(kind: .onDevice, status: .online, count: 1, device: .iPad).holdingSync(true)
        #expect(row.isNotSyncing)
        #expect(row.badge == "On My iPad")
        #expect(row.spokenStatus == "On My iPad. Not syncing. Requires ShotDex Unlock.")
    }

    /// A read that finished a moment "after" now — the stored stamp and the
    /// clock disagree by a fraction — still reads as the past, never "in 0 sec."
    @Test func justReadIsNeverInTheFuture() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let nas = SourceRowText(kind: .server(protocolName: "SMB"), status: .online, count: 20, lastReadAt: now.addingTimeInterval(0.6))
        #expect(!nas.detail(now: now).contains("in "))
        #expect(nas.detail(now: now).hasPrefix("SMB · 20 items · indexed"))
    }
}
