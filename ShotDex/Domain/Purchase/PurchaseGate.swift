import Foundation

/// Every action that needs ShotDex Unlock once the free week is over — the
/// gate table of FS-27 §3.2, one source for iPhone, iPad, the Duo and the Mac
/// (menus, shortcuts, drag and drop and Shortcuts read it too). A new way to
/// save, back up, download or sync is a new case here, never a check written
/// at the call site. Words live in `UnlockCopy`; this only says which case.
enum PaidAction: String, CaseIterable, Sendable, Hashable {
    // The Viewer.
    /// Rotate in the Viewer or on a selection (intent question 2).
    case viewerRotate
    /// Trim a video in the Viewer (intent question 2).
    case viewerTrim
    // Other tools' output.
    /// Save and Export of an edited photo, Mac (FS-18.03 §4). The original
    /// and an unedited photo are free.
    case photoExport
    case collageSave
    /// Save as Copy and Save Changes in Markup (FS-05.05).
    case markupSave
    case combineSave
    case resizeSave
    case compressVideos
    // Backup and writing files elsewhere.
    case backupCreateJob
    case backupNow
    /// The next pass of a continuous backup job.
    case backupContinue
    /// Upload to Server (FS-15, intent question 6).
    case uploadToServer
    /// Common Photos copy or move, Mac (FS-19.08, intent question 6).
    case commonPhotosTransfer
    // Downloads.
    case importFromServer
    /// Keep on This iPhone/iPad/Mac for a server photo.
    case keepServerPhoto
    case saveServerPhotoToPhotos
    /// Copy from a drive, a card or a camera (FS-20), or from Files (FS-10)
    /// into this device (intent question 5).
    case copyFromDrive
    case copyFromCard
    case copyFromFiles
    // Sync.
    /// First index, rescan or new files of a folder, drive or server source.
    case sourceSync
    /// On-Server Check (FS-19.07).
    case onServerCheck
    /// The index shared through iCloud (intent question 7).
    case sharedIndex

    /// The sentence the Unlock sheet opens with (FS-27 §3.2, second column).
    var reason: GateReason {
        switch self {
        case .photoExport: .exportingEditedPhotos
        case .viewerRotate: .savingRotatedPhotos
        case .viewerTrim: .savingTrimmedVideos
        case .collageSave: .savingCollages
        case .markupSave: .savingMarkup
        case .combineSave: .savingCombinedPhotos
        case .resizeSave: .savingResizedCopies
        case .compressVideos: .compressingVideos
        case .backupCreateJob, .backupNow, .backupContinue, .uploadToServer, .commonPhotosTransfer: .backingUp
        case .importFromServer, .keepServerPhoto, .saveServerPhotoToPhotos: .downloadingFromServers
        case .copyFromDrive, .copyFromCard, .copyFromFiles: .copyingToDevice
        case .sourceSync, .onServerCheck, .sharedIndex: .syncingSources
        }
    }

    /// The line under the sentence: what is still intact (FS-27 §5 "Chỗ
    /// chặn": nothing is lost by closing the sheet).
    var followUp: GateFollowUp {
        switch self {
        case .photoExport, .viewerRotate: .photosUnchanged
        case .collageSave, .markupSave, .combineSave, .resizeSave: .workStaysOpen
        case .viewerTrim, .compressVideos: .originalsKept
        case .backupNow, .backupContinue: .backupPaused
        // Nothing was running yet: no backup to call paused (row 29g).
        case .uploadToServer: .nothingUploaded
        case .commonPhotosTransfer: .nothingTransferred
        case .importFromServer, .keepServerPhoto, .saveServerPhotoToPhotos: .canStillBrowse
        case .backupCreateJob, .copyFromDrive, .copyFromCard, .copyFromFiles: .nothingCopied
        case .sourceSync: .sourceAdded
        case .onServerCheck, .sharedIndex: .resumesAfterUnlock
        }
    }
}

/// The sentence on the Unlock sheet for a gated action — FS-27 §3.2.
enum GateReason: String, CaseIterable, Sendable, Hashable {
    case savingRotatedPhotos
    case savingTrimmedVideos
    case exportingEditedPhotos
    case savingCollages
    case savingMarkup
    case savingCombinedPhotos
    case savingResizedCopies
    case compressingVideos
    case backingUp
    case downloadingFromServers
    case copyingToDevice
    case syncingSources

    /// The board state the sheet draws (`PH_Unlock` `state`).
    var kind: GateKind {
        switch self {
        case .savingRotatedPhotos, .savingTrimmedVideos, .exportingEditedPhotos,
             .savingCollages, .savingMarkup, .savingCombinedPhotos, .savingResizedCopies,
             .compressingVideos:
            .save
        case .backingUp: .backup
        case .downloadingFromServers, .copyingToDevice: .download
        case .syncingSources: .sync
        }
    }
}

/// The four gate states of the boards: `gateSave`, `gateBackup`,
/// `gateDownload`, `gateSync`.
enum GateKind: String, CaseIterable, Sendable, Hashable {
    case save
    case backup
    case download
    case sync
}

/// The second line of the gate card. Some name the thing they speak of —
/// the backup job, the server, the source — when the gate passes one.
enum GateFollowUp: String, CaseIterable, Sendable, Hashable {
    case photosUnchanged
    case workStaysOpen
    case originalsKept
    case backupPaused
    /// Upload to Server: nothing went up.
    case nothingUploaded
    /// Common Photos copy or move: no photo moved or copied.
    case nothingTransferred
    case canStillBrowse
    case nothingCopied
    case sourceAdded
    /// On-Server Check, the shared index: nothing was added, it starts again.
    case resumesAfterUnlock
}

/// What stays free after the week (FS-27 §3.1) — listed so a test can prove
/// none of it opens the sheet (AC-15) and a reviewer can see the line.
enum FreeAction: String, CaseIterable, Sendable, Hashable {
    case browseLibrary, search, filter, statistics, viewer, info, slideshow, externalDisplay, widgets
    case useMarkup, undo
    case delete, recentlyDeleted, hide, revertToOriginal, reopenSavedEdits
    case shareOriginal
    case rate, flag, favorite, albums, smartAlbums, addToCollection, keywords, caption, adjustDateLocation
    case duplicates, eventAlbums, showInPhotosApp
    case addSource, indexPhotosLibrary, browseIndexedSource, openServerPhoto
    case unlockSheet, restorePurchases, settings
}

/// What a gate does with an action (FS-27 §5 "Chỗ chặn").
enum GateDecision: Sendable, Equatable {
    /// Run it.
    case proceed
    /// Open the Unlock sheet for this action (`UnlockPrompt.gate`): its
    /// sentence and follow-up line; run it after a purchase.
    case needsUnlock(PaidAction)
    /// The purchase has not been read yet this launch (`AccessState.checking`):
    /// read it, then ask again — never the sheet for someone who may own it.
    case checkPurchase
}

enum PurchaseGate {
    /// The decision for `action` under `state`.
    static func decide(_ action: PaidAction, state: AccessState) -> GateDecision {
        switch state {
        case .trial, .unlocked: .proceed
        case .checking: .checkPurchase
        case .locked: .needsUnlock(action)
        }
    }

    /// The decision after `.checkPurchase` was answered: a purchase still
    /// unread counts as not bought, so the gate never waits for ever.
    static func decideAfterCheck(_ action: PaidAction, state: AccessState) -> GateDecision {
        state == .checking ? .needsUnlock(action) : decide(action, state: state)
    }
}

/// A gate checked at the start of a piece of work, not at its end (FS-27 §5,
/// AC-8, AC-27): a Markup session that began while paid actions were
/// allowed may save its own output even if the week ends or the purchase is
/// refunded meanwhile; the next session asks again. Only Markup keeps a
/// session — every other output (an export, a collage, a compress) is gated
/// when it starts, and once started it runs to the end.
struct GateSession: Sendable, Equatable {
    /// Paid actions were allowed at some point since the session began —
    /// when it opened, or later (the purchase was read, or bought).
    private(set) var startedAllowed: Bool

    init(startedWith state: AccessState) {
        startedAllowed = state.allowsPaidActions
    }

    /// The state changed while the session is open. An allowed state is
    /// kept for the rest of the session (a refund or the week's end does not
    /// take back a session that could already save); a locked one changes
    /// nothing.
    mutating func observe(_ state: AccessState) {
        if state.allowsPaidActions { startedAllowed = true }
    }

    /// The decision for an output of this session.
    func decide(_ action: PaidAction, now state: AccessState) -> GateDecision {
        startedAllowed ? .proceed : PurchaseGate.decide(action, state: state)
    }
}
