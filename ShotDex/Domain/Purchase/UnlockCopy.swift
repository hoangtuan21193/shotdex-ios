import Foundation

/// Every string the Unlock sheet and the Settings row show, on iOS and the
/// Mac (FS-27 §3.2, §5, §6). The gate table and the sheet's state are cases
/// (`PurchaseGate`, `UnlockSheetRules`); this turns them into words.
enum UnlockCopy {
    /// Which device "this iPhone" names in the copy-to-device sentence.
    enum Device: Sendable {
        case iPhone, iPad, mac
    }

    static let title = String(localized: "Unlock ShotDex", comment: "Unlock sheet: title")
    static let titleUnlocked = String(localized: "ShotDex Is Unlocked", comment: "Unlock sheet: title once ShotDex Unlock is owned")
    static let subtitle = String(localized: "One purchase. No subscription.", comment: "Unlock sheet: line under the title")
    static let withUnlock = String(localized: "With Unlock", comment: "Unlock sheet: heading over what the purchase adds")
    static let alwaysFree = String(localized: "Always Free", comment: "Unlock sheet: heading over what stays free without the purchase")
    static let alwaysFreeLine = String(localized: "Browse your library, see every detail and organize your photos.", comment: "Unlock sheet: the one line under Always Free")
    static let thankYou = String(localized: "Thank you!", comment: "Unlock sheet: headline after ShotDex Unlock is bought")
    static let thankYouLine = String(localized: "Every tool in ShotDex is now yours, on iPhone, iPad and Mac.", comment: "Unlock sheet: line under Thank you!")
    static let restore = String(localized: "Restore Purchases", comment: "Unlock sheet and Settings: ask the App Store for purchases made on this Apple Account")
    static let close = String(localized: "Close", comment: "Unlock sheet: close button")
    /// VoiceOver for the lock mark next to a paid action (FS-27 §5, AC-19).
    static let requiresUnlock = String(localized: "Requires ShotDex Unlock", comment: "VoiceOver label of the small lock next to an action that needs the purchase")
    /// The editor's pill, once per session after the free week (FS-27 §5, AC-22).
    static let editorPill = String(localized: "Editing is free. Saving needs ShotDex Unlock.", comment: "Editor: short notice over the photo once per session when saving needs the purchase")
    /// A file photo's edit held in the editor because saving needs the purchase (FS-27 §5) — iOS and Mac.
    static let editedNotSaved = String(localized: "Edited · Not Saved", comment: "Editor toolbar, iOS and Mac: a file photo's edit is kept in the editor but not saved, because saving needs ShotDex Unlock; opens the Unlock sheet")
    /// The banner after a refund (AC-8), and the sheet's card then.
    static let refunded = String(localized: "ShotDex Unlock was refunded.", comment: "Banner and Unlock sheet card after the purchase was refunded")

    /// The five rows of `With Unlock`, in the boards' order.
    static let paidRows: [(systemImage: String, text: String)] = [
        ("pencil.tip.crop.circle", String(localized: "Save Markup, rotations and trims", comment: "Unlock sheet, With Unlock row")),
        ("square.grid.2x2", String(localized: "Save collages and combined photos", comment: "Unlock sheet, With Unlock row")),
        ("arrow.up.left.and.arrow.down.right", String(localized: "Resize photos and compress videos", comment: "Unlock sheet, With Unlock row")),
        ("icloud.and.arrow.up", String(localized: "Back up to your NAS or server", comment: "Unlock sheet, With Unlock row")),
        ("server.rack", String(localized: "Server downloads and source syncing", comment: "Unlock sheet, With Unlock row")),
    ]

    // MARK: The free trial

    static let trialEnded = String(localized: "Free Trial Ended", comment: "Unlock sheet card: the free week is over")

    /// `Free Trial · 5 Days Left` — the sheet's card and the Settings value.
    static func trialLeft(_ daysLeft: Int) -> String {
        switch daysLeft {
        case ...0: String(localized: "Free Trial · Ends Today", comment: "Unlock sheet card and Settings value: the free week ends today")
        case 1: String(localized: "Free Trial · 1 Day Left", comment: "Unlock sheet card and Settings value: the free week ends tomorrow")
        default: String(localized: "Free Trial · \(daysLeft) Days Left", comment: "Unlock sheet card and Settings value: days left in the free week")
        }
    }

    /// `Ends Dec 8`.
    static func endsOn(_ date: Date) -> String {
        String(localized: "Ends \(shortDate(date))", comment: "Unlock sheet card: the day the free week ends, e.g. Ends Dec 8")
    }

    /// `Dec 8`.
    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: Reminders and Onboarding (row 29h)

    /// The one banner the day before the free trial ends (AC-29).
    static let endsTomorrow = String(localized: "Your free trial ends tomorrow.", comment: "Banner shown once, the day before the 7-day free trial ends")

    /// The line under Onboarding's Continue (AC-28).
    static func onboarding(_ line: OnboardingPurchaseLine) -> String {
        switch line {
        case .price(let price):
            String(localized: "7-day free trial. Then \(price) once to keep saving, backing up and syncing — browsing and organizing stay free.", comment: "Onboarding: line under Continue (iOS), under the privacy line of the Mac first run; the price comes from the App Store, e.g. $9.99")
        case .noPrice:
            String(localized: "7-day free trial. Then a one-time purchase to keep saving, backing up and syncing — browsing and organizing stay free.", comment: "Onboarding: line under Continue (iOS), under the privacy line of the Mac first run, while the App Store price is not loaded")
        }
    }

    // MARK: Gates (FS-27 §3.2)

    static func sentence(_ reason: GateReason, device: Device) -> String {
        switch reason {
        case .savingEdits: String(localized: "Saving edits needs ShotDex Unlock.", comment: "Unlock sheet card: Save, Export or Share in the editor, Paste Edits")
        case .savingRotatedPhotos: String(localized: "Saving rotated photos needs ShotDex Unlock.", comment: "Unlock sheet card: Rotate on photos, in the viewer or on a selection")
        case .savingTrimmedVideos: String(localized: "Saving trimmed videos needs ShotDex Unlock.", comment: "Unlock sheet card: Save in Trim, the viewer's video cutter")
        case .exportingEditedPhotos: String(localized: "Exporting edited photos needs ShotDex Unlock.", comment: "Unlock sheet card, Mac: Save and Export of photos that carry changes such as Markup or a rotation; originals are free")
        case .exportingVideo: String(localized: "Exporting video needs ShotDex Unlock.", comment: "Unlock sheet card: Export or Share in Video Studio")
        case .savingCollages: String(localized: "Saving collages needs ShotDex Unlock.", comment: "Unlock sheet card: Save in Collage")
        case .savingMarkup: String(localized: "Saving Markup needs ShotDex Unlock.", comment: "Unlock sheet card: Save as Copy or Save Changes in Markup, the tool that puts text, shapes and drawings on a photo")
        case .savingCombinedPhotos: String(localized: "Saving combined photos needs ShotDex Unlock.", comment: "Unlock sheet card: Save in Combine (Panorama, HDR, Focus Stack)")
        case .savingResizedCopies: String(localized: "Saving resized copies needs ShotDex Unlock.", comment: "Unlock sheet card: Save in Resize")
        case .compressingVideos: String(localized: "Compressing videos needs ShotDex Unlock.", comment: "Unlock sheet card: Compress in Compress Videos")
        case .backingUp: String(localized: "Backing up needs ShotDex Unlock.", comment: "Unlock sheet card: Backup, Upload to Server, Common Photos")
        case .downloadingFromServers: String(localized: "Downloading from servers needs ShotDex Unlock.", comment: "Unlock sheet card: Import from Server, Keep on this device or Save to Photos for a server photo")
        case .copyingToDevice:
            switch device {
            case .iPhone: String(localized: "Copying photos to this iPhone needs ShotDex Unlock.", comment: "Unlock sheet card: copy from a drive, card, camera or Files, on iPhone")
            case .iPad: String(localized: "Copying photos to this iPad needs ShotDex Unlock.", comment: "Unlock sheet card: copy from a drive, card, camera or Files, on iPad")
            case .mac: String(localized: "Copying photos to this Mac needs ShotDex Unlock.", comment: "Unlock sheet card: copy from a drive, card, camera or Files, on the Mac")
            }
        case .syncingSources: String(localized: "Syncing sources needs ShotDex Unlock.", comment: "Unlock sheet card: index or rescan a folder, drive or server source, On-Server Check, shared index")
        }
    }

    static func followUp(_ followUp: GateFollowUp, subject: String?) -> String {
        switch followUp {
        case .editsStayOpen: return String(localized: "Your edits stay open in the editor.", comment: "Unlock sheet card, under the sentence: closing the sheet keeps the edits")
        case .photosUnchanged: return String(localized: "Your photos weren't changed.", comment: "Unlock sheet card, under the sentence: Rotate or Save and Export did not touch the photos")
        case .draftKept: return String(localized: "Your project is saved as a draft.", comment: "Unlock sheet card, under the sentence: Video Studio project still saved")
        case .workStaysOpen: return String(localized: "Nothing you made is lost.", comment: "Unlock sheet card, under the sentence: Collage, Combine or Resize keeps what was made")
        case .originalsKept: return String(localized: "Your videos weren't changed.", comment: "Unlock sheet card, under the sentence: Compress Videos or Trim did not start")
        case .nothingCopied: return String(localized: "Nothing was copied.", comment: "Unlock sheet card, under the sentence: copy to this device did not start")
        case .nothingTransferred: return String(localized: "Nothing was moved or copied.", comment: "Unlock sheet card, under the sentence: a Common Photos move or copy did not start")
        case .nothingUploaded: return String(localized: "Nothing was uploaded.", comment: "Unlock sheet card, under the sentence: Upload to Server did not start")
        case .backupPaused:
            if let subject {
                return String(localized: "Backup to \(subject) is paused. Nothing on \(subject) was removed.", comment: "Unlock sheet card, under the sentence: the named backup server; the job is kept")
            }
            return String(localized: "Backup is paused. Nothing on your server was removed.", comment: "Unlock sheet card, under the sentence: the job is kept")
        case .canStillBrowse:
            if let subject {
                return String(localized: "You can still browse \(subject).", comment: "Unlock sheet card, under the sentence: the named server stays browsable")
            }
            return String(localized: "You can still browse your servers.", comment: "Unlock sheet card, under the sentence: servers stay browsable")
        case .sourceAdded:
            if let subject {
                return String(localized: "\(subject) was added. It syncs as soon as you unlock.", comment: "Unlock sheet card, under the sentence: the named source is in the list and syncs after the purchase")
            }
            return String(localized: "Your source was added. It syncs as soon as you unlock.", comment: "Unlock sheet card, under the sentence: the source is in the list and syncs after the purchase")
        case .resumesAfterUnlock:
            return String(localized: "It starts again as soon as you unlock.", comment: "Unlock sheet card, under the sentence: On-Server Check or the shared index waits for the purchase")
        }
    }

    // MARK: Buttons and the footer

    static func primary(_ primary: UnlockSheetContent.Primary) -> String {
        switch primary {
        case .unlock(let price), .purchasing(let price):
            String(localized: "Unlock for \(price)", comment: "Unlock sheet: the purchase button; the price comes from the App Store, e.g. Unlock for $9.99")
        case .waitingForApproval: String(localized: "Waiting for Approval", comment: "Unlock sheet: button while Ask to Buy waits for a parent")
        case .unavailable: String(localized: "Unlock", comment: "Unlock sheet: the purchase button while no price is known")
        case .tryAgain: String(localized: "Try Again", comment: "Unlock sheet: retry after a failed purchase")
        case .done: String(localized: "Done", comment: "Unlock sheet: close after the purchase")
        }
    }

    static func footer(_ footer: UnlockSheetContent.Footer) -> String {
        switch footer {
        case .worksEverywhere: worksEverywhere
        case .askToBuy: String(localized: "Someone in your family needs to approve this purchase. ShotDex unlocks as soon as they do.", comment: "Unlock sheet: Ask to Buy is waiting for a parent")
        case .offline, .restoreFailed(.network): offline
        case .productUnavailable: String(localized: "ShotDex Unlock isn't available right now. Try again later.", comment: "Unlock sheet: the App Store does not list the product")
        case .paymentsOff, .purchaseFailed(.notAllowed): String(localized: "Purchases are turned off on this device.", comment: "Unlock sheet: Screen Time turned In-App Purchases off")
        case .purchaseFailed(.network): String(localized: "Couldn't complete the purchase. Check your connection and try again.", comment: "Unlock sheet: the purchase failed for the connection")
        case .purchaseFailed: String(localized: "The App Store couldn't complete the purchase. Try again.", comment: "Unlock sheet: the purchase failed for another reason")
        case .nothingToRestore: String(localized: "No purchases to restore for this Apple Account.", comment: "Unlock sheet and Settings: Restore Purchases found nothing")
        case .restoreFailed: String(localized: "Couldn't restore purchases. Check your connection and try Restore Purchases again.", comment: "Unlock sheet: Restore Purchases failed")
        }
    }

    static let worksEverywhere = String(localized: "Works on iPhone, iPad and Mac with the same Apple Account.", comment: "Unlock sheet: footer, the purchase covers every device")
    static let offline = String(localized: "Can't reach the App Store. Check your connection.", comment: "Unlock sheet: no connection to load the price or restore")

    // MARK: Settings (AC-18)

    static let settingsRow = String(localized: "ShotDex Unlock", comment: "Settings row: the one-time purchase; opens the Unlock sheet")
    /// Mac Settings › General: the push button beside the status (row 29i).
    static let settingsUnlockButton = String(localized: "Unlock…", comment: "Mac Settings › General, ShotDex Unlock row: button that opens the Unlock sheet")

    /// The sidebar's short form at regular width (FS-08.01b §2: the value
    /// trails the title in a 320pt column): `5 Days Left`, `Unlocked`.
    static func shortStatus(_ value: UnlockStatusValue) -> String {
        switch value {
        case .trial(let daysLeft):
            switch daysLeft {
            case ...0: String(localized: "Ends Today", comment: "Settings sidebar, ShotDex Unlock row value: the free week ends today")
            case 1: String(localized: "1 Day Left", comment: "Settings sidebar, ShotDex Unlock row value: the free week ends tomorrow")
            default: String(localized: "\(daysLeft) Days Left", comment: "Settings sidebar, ShotDex Unlock row value: days left in the free week")
            }
        case .unlocked, .developerBuild: status(.unlocked)
        case .notUnlocked, .checking: status(value)
        }
    }

    static func status(_ value: UnlockStatusValue) -> String {
        switch value {
        case .trial(let daysLeft): trialLeft(daysLeft)
        case .unlocked: String(localized: "Unlocked", comment: "Settings, ShotDex Unlock row value: bought")
        case .developerBuild: String(localized: "Unlocked · Developer Build", comment: "Settings, ShotDex Unlock row value: a build the developer installed by hand")
        case .notUnlocked: String(localized: "Not Unlocked", comment: "Settings, ShotDex Unlock row value: the free week is over and nothing was bought")
        case .checking: String(localized: "Checking…", comment: "Settings, ShotDex Unlock row value: the purchase is still being read")
        }
    }
}
