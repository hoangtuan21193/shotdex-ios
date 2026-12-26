import Foundation
import ShotDexKit

/// UserDefaults keys shared between the Settings UI and the feature models.
enum SettingsKeys {
    /// Read and Write .xmp Sidecars (FS-19.02 §5). Unwritten means on.
    static let readsAndWritesSidecars = "sources.sidecars"

    /// Allow streaming EXIF from iCloud over cellular/expensive paths during
    /// automatic index runs. Wi-Fi is always allowed. Defaults to false.
    static let allowCellularIndexing = "index.allowCellular"

    /// Persisted grid density (column count in `GridDensity.columnRange`),
    /// shared by the Library and Album Detail grids. Sanitized via
    /// `GridDensity.clamped`.
    static let gridColumns = "grid.columns"

    /// The Library grid's sort order (`SortOption.rawValue`). A preference,
    /// not scene state: the order a photographer picked is still the order
    /// they want tomorrow.
    static let librarySort = "grid.sort"

    /// Photos' aspect-ratio grid: tiles keep each photo's shape and rows are
    /// justified to the width. Defaults to false — the square grid is what
    /// every photo app opens on, and the shape grid is a deliberate choice.
    static let aspectRatioGrid = "grid.aspectTiles"

    /// Points the Video Studio's timeline has been dragged taller than the
    /// height its lanes need, on a regular-width window. Zero by default: the
    /// app's own answer is that the surplus belongs around the frame, and
    /// this is how the user says otherwise. Final Cut for iPad publishes the
    /// same handle.
    static let videoTimelineExtraHeight = "video.timelineExtraHeight"

    /// Show the compact RAW/JPG/HEIC/MOV-style badge at the top-leading corner
    /// of every grid thumbnail. Defaults to true.
    static let showFileTypeBadge = "display.showFileType"

    /// Keep the display awake — and auto-dim via a black overlay after an idle
    /// period — while indexing runs. Defaults to false.
    static let keepScreenAwake = "index.keepScreenAwake"
    /// `KeepScreenAwake` raw value: off, while indexing or the on-server
    /// check runs, or the whole time ShotDex is open (user 2026-11-11).
    /// Unset: the old Boolean above decides between off and while working.
    static let keepScreenAwakeMode = "index.keepScreenAwakeMode"

    /// Reverse-geocode photo coordinates into place names after an index run, so
    /// searching for a city works. Defaults to **true** (read through an
    /// `object(forKey:)` nil check, never plain `bool(forKey:)`, which answers
    /// false for an unwritten key). Uses the network, hence a switch: it is the
    /// only part of indexing that talks to a server about where the user has been.
    static let lookUpPlaces = "index.lookUpPlaces"

    /// Mac Settings › Sources › Pause Indexing on Battery Power (FS-18.04 §3
    /// AC-75): automatic indexing waits while the Mac runs on its battery.
    /// Defaults to true; read through `IndexPowerPolicy.pausesOnBattery`.
    static let pausesIndexingOnBattery = "index.pauseOnBattery"

    /// Mac Settings › Sources › Prevent Sleep While Indexing: an index run
    /// keeps the Mac from idle sleep. Defaults to true (an overnight index
    /// finishes); on battery, Pause Indexing on Battery Power stops it first.
    static let preventsSleepWhileIndexing = "index.preventSleep"

    /// Mac Settings › Sources › When a Drive Is Disconnected: what a drive
    /// added from now on starts with (`SourceStore.WhenUnplugged` raw value);
    /// the switch also sets every drive there is. Defaults to keepPhotos.
    static let whenDriveUnplugged = "sources.whenDriveUnplugged"

    /// Mac Settings › Sources › Scan for People and Pets: keep the subject
    /// scan going over the whole library, photos indexed later included.
    /// Defaults to false — the scan decodes every photo, so it is asked for,
    /// never assumed (the same opt-in as iOS's Find People and Pets).
    static let scansPeopleAndPets = "subjects.scanAutomatically"

    /// Mac Settings › Sources › Previews › Cache Size Limit, in gigabytes
    /// (one of `PreviewCachePolicy.limitChoices`); read through
    /// `PreviewCachePolicy.limit(from:)`.
    static let previewCacheLimitGB = "previews.limitGB"

    /// Share index results with the other devices on this iCloud account
    /// through CloudKit (intent 2026-11-02-icloud-shared-index). Defaults to
    /// **true**, read through an `object(forKey:)` nil check.
    static let sharesIndex = "index.sharesAcrossDevices"
    /// The CloudKit zone exists — skips one round trip per sync.
    static let sharedIndexZoneCreated = "index.share.zoneCreated"
    /// Archived `CKServerChangeToken` of the last pull.
    static let sharedIndexChangeToken = "index.share.changeToken"
    /// Seconds since 1970 of the last successful pull or push.
    static let sharedIndexLastSync = "index.share.lastSync"
    /// Set while iCloud refuses this device's results for lack of space
    /// (`IndexShareService.PushStop.iCloudFull`); cleared by the next push
    /// that gets anything up. Settings says so instead of "Last synced".
    static let sharedIndexICloudFull = "index.share.iCloudFull"
    /// Mac: index only photos whose original is on this Mac — no iCloud
    /// download, no derivative. Defaults to false.
    static let indexesOriginalsOnly = "index.originalsOnly"
    /// "The Mac indexes for every device." On the Mac, its own switch; on
    /// iPhone and iPad, the value last pulled from iCloud.
    static let macIndexesForAll = "index.macIndexesForAll"
    /// Name of the Mac that turned `macIndexesForAll` on, for the iPhone's
    /// Settings line.
    static let macIndexesForAllName = "index.macIndexesForAllName"
    /// iPhone/iPad: index here anyway even though the Mac indexes for every
    /// device. Defaults to false.
    static let ignoresMacIndex = "index.ignoresMacIndex"
    /// Seconds each photo is held during a slideshow.
    static let slideshowSeconds = "slideshow.seconds"
    /// Whether a video starts playing on its own when its page opens.
    static let autoplayVideos = "playback.autoplayVideos"
    /// Whether the viewer renders HDR photos at their full brightness.
    static let viewFullHDR = "display.viewFullHDR"
    /// External Display › Show Info (FS-26 §4, §7): the camera line under
    /// the photo on the external screen. Defaults to false.
    static let externalDisplayShowsInfo = "externalDisplay.showsInfo"
    /// External Display › Match iPad Zoom / Match iPhone Zoom (FS-26 §4, §7;
    /// one key, the label names the device): the external screen shows the
    /// part of the photo the device shows. Defaults to true.
    static let externalDisplayMatchesZoom = "externalDisplay.matchesZoom"
    /// Settings › AI (FS-08.07 §3): `AIChoice.stored`; unset = the default.
    static let aiSearch = "ai.search"

    /// How much metadata a photo takes with it when it leaves the app — a
    /// `MetadataLevel` raw value (FS-08.06 §4). The default for every way out:
    /// Share, Save Copy, Paste Edits, Resize, drag. Unwritten means All
    /// Metadata, like Photos: a photographer sharing with a client usually
    /// wants the camera, the lens and the place to go with the picture.
    static let shareMetadataLevel = "share.metadataLevel"

    /// JPEG or HEIC, as Save Markup was left (`PhotoOutputFormat` raw value).
    static let markupFormat = "markup.format"
    /// The on/off Include Location switch the level replaced. Read once at
    /// launch — off becomes No Location — and then removed.
    static let legacyShareIncludesLocation = "share.includeLocation"

    /// Set once the Statistics dashboard has seeded its default charts, so a
    /// board a user deliberately cleared isn't re-seeded on next launch.
    static let hasSeededStatCharts = "stats.didSeedCharts"
    /// Set once the six-chart seed of FS-07.01 §3 has run — on a fresh install
    /// with the whole set, on an install seeded with the old two by appending
    /// the other four. Never cleared, so a deleted chart does not grow back.
    static let hasSeededStatChartsV2 = "stats.didSeedCharts.v2"
    /// The Insights card on Statistics. Unwritten means shown; Hide Insights
    /// in the card's menu writes false, Settings → Display → Show Insights
    /// writes it back.
    static let showsInsights = "stats.showsInsights"

    /// Daily "On This Day" reminder on/off. Defaults to false — notification
    /// permission is only asked for once the user turns it on.
    static let onThisDayNotificationsEnabled = "notifications.onThisDay"

    /// Reminder time as minutes since local midnight, default 540 (09:00). Read
    /// through an `object(forKey:)` nil check, never plain `integer(forKey:)`:
    /// that answers 0 for an unwritten key, which would schedule at midnight
    /// while the picker shows 09:00.
    static let onThisDayNotifyMinutes = "notifications.onThisDayMinutes"

    /// JSON-encoded user-created resize/compression presets. Built-in Original,
    /// 4K, 2048 px and 1080 px presets are code-defined and never stored here.
    static let compressionPresets = "export.compressionPresets"

    /// JSON-encoded `FileExportSettings`: what Export… remembers (FS-03.07b §3).
    static let fileExportSettings = "export.files.settings"

    /// JSON-encoded folders Export… wrote to: bookmarks and the recents list
    /// (FS-03.07b §4).
    static let fileExportFolders = "export.files.folders"
    /// Memory cards shown once, by bookmark (FS-20 §4).
    static let ingestCards = "ingest.cards"
    /// Card import choices: destination, folders, names, metadata, Eject (FS-20 §6).
    static let ingestSettings = "ingest.settings"
    /// The Sync sheet's ticks, as `EditorSyncGroups` JSON (FS-03.09b §2).
    static let editorSyncGroups = "editor.sync.groups"

    /// Per-source counters used by `_SHOTDEX_EDITED_N` and
    /// `_SHOTDEX_COMPRESSED_N` output filenames.
    static let outputFilenameIndexes = "export.outputFilenameIndexes"

    /// JSON-encoded saved overlay layer sets — the editor's reusable signatures.
    /// The images they reference live as files under `Application Support`.
    static let overlaySignatures = "editor.overlaySignatures"

    /// JSON-encoded watermark choice of the export forms (FS-05.04 §5): the
    /// preset, Position, Margin, Size, Opacity and whether it is on — one
    /// configuration shared by Resize, Export and the server export sheet.
    static let watermarkExport = "watermark.export"

    /// Watermark When Sharing (FS-05.04 §4): the preset id, or unwritten for
    /// Off.
    static let watermarkSharing = "watermark.sharing"

    /// JSON-encoded most-recently-used typefaces, so the full installed-font list
    /// has to be searched once rather than once per photo.
    static let overlayRecentFonts = "editor.overlayRecentFonts"

    /// JSON-encoded user collage presets (frame + style, no text).
    static let collagePresets = "collage.presets"

    /// `DuplicatesFilter` of the Duplicates list. Unwritten (or empty) means Exact.
    static let duplicateKindFilter = "duplicates.kindFilter"

    /// `DuplicateSort` raw value of the group list. Unwritten means `.easiestFirst`.
    static let duplicateSort = "duplicates.sort"

    /// Copies per row on a Duplicates card, as the user pinched it — one per
    /// width class, like the Library grid's density. Unwritten means 2 compact,
    /// 3 regular.
    static let duplicateCopyColumnsCompact = "duplicates.copyColumns.compact"
    static let duplicateCopyColumnsRegular = "duplicates.copyColumns.regular"

    /// Group count of the last duplicate grouping, so the Collections tab token
    /// can show it without loading every hash. Unwritten means never scanned.
    static let duplicateGroupCount = "duplicates.lastGroupCount"
    /// Event Albums: events found since the last Create that wait for review —
    /// the "3 New" on the Utilities row (FS-25.03 §1).
    static let eventAlbumsWaitingCount = "eventAlbums.waitingCount"
    /// Bytes keeping one per group would free, as of the last load — the
    /// "~X GB to free" under Duplicates in Collections (FS-06.06 §7.1).
    static let duplicateFreeBytes = "duplicates.lastFreeBytes"
    /// `["day": "2026-10-17", "bytes": Int]` — what Duplicates deleted today.
    static let duplicateFreedToday = "duplicates.freedToday"

    /// JSON-encoded user looks — the presets saved from an edit and applied to
    /// other photos. Look-only recipes, so they are small.
    static let lookPresets = "editor.lookPresets"

    /// Which side the editor's wide-screen tool sidebar sits on
    /// (`EditorSidebarEdge` raw value). Unwritten means trailing, the side
    /// Lightroom puts its develop panels on.
    static let editorSidebarEdge = "editor.sidebarEdge"
    /// Width of that sidebar in points, clamped to
    /// `EditorLayoutMetrics.sidebarWidthRange`. Unwritten means the default width.
    static let editorSidebarWidth = "editor.sidebarWidth"
    /// Whether the sidebar is collapsed so the photo has the whole window.
    static let editorSidebarHidden = "editor.sidebarHidden"
}

extension MetadataLevel {
    /// The Settings default for every way a photo leaves the app.
    static func sharingDefault(in defaults: UserDefaults = .standard) -> MetadataLevel {
        defaults.string(forKey: SettingsKeys.shareMetadataLevel).flatMap(MetadataLevel.init(rawValue:)) ?? .all
    }

    /// Carries the old Include Location switch over once: off becomes No
    /// Location, on (or never touched) leaves the default. The old key is
    /// removed either way, so this does nothing the second time.
    static func migrateLegacySharingSwitch(in defaults: UserDefaults = .standard) {
        guard let includesLocation = defaults.object(forKey: SettingsKeys.legacyShareIncludesLocation) as? Bool
        else { return }
        if !includesLocation, defaults.string(forKey: SettingsKeys.shareMetadataLevel) == nil {
            defaults.set(MetadataLevel.noLocation.rawValue, forKey: SettingsKeys.shareMetadataLevel)
        }
        defaults.removeObject(forKey: SettingsKeys.legacyShareIncludesLocation)
    }
}

/// When ShotDex keeps the screen from locking (FS-08.02 §3).
enum KeepScreenAwake: String, CaseIterable, Identifiable, Sendable {
    case off
    /// While indexing or the on-server check runs.
    case whileWorking
    /// The whole time ShotDex is on screen.
    case always

    var id: String { rawValue }

    /// The stored choice; before it existed, the old switch's Boolean.
    static var stored: KeepScreenAwake {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: SettingsKeys.keepScreenAwakeMode), let mode = KeepScreenAwake(rawValue: raw) { return mode }
        return defaults.bool(forKey: SettingsKeys.keepScreenAwake) ? .whileWorking : .off
    }

    var title: String {
        switch self {
        case .off: String(localized: "Off", comment: "Settings, Keep Screen Awake: the screen locks as usual")
        case .whileWorking: String(localized: "While Working", comment: "Settings, Keep Screen Awake: while indexing or the on-server check runs")
        case .always: String(localized: "While ShotDex Is Open", comment: "Settings, Keep Screen Awake: the whole time the app is on screen")
        }
    }

    /// The value line under the row.
    var detail: String {
        switch self {
        case .off: String(localized: "The screen locks as usual", comment: "Settings, Keep Screen Awake value line when off")
        case .whileWorking: String(localized: "While indexing or checking the server", comment: "Settings, Keep Screen Awake value line, while working")
        case .always: String(localized: "The screen stays on while ShotDex is open", comment: "Settings, Keep Screen Awake value line, always")
        }
    }
}
