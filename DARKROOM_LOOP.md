# Darkroom loop — every screen (DESIGN.md §2a)

User 2026-12-05: "loop apply all màn hình". Branch `design/darkroom`. One row per iteration:
code + the matching boards (PH/IP/DI/DC, always dark), build, screenshot on iPhone + iPad + Duo inner,
two review rounds, commit (explicit paths), publish boards. This header is the loop's memory — read it
first after a compaction; never clear the session.

Rules per row:
- Page `DarkroomTheme.background`; lists/forms through `.themedList()`; section headers through
  `ListSectionHeader` / `SectionHeader` (renamed 2026-12-05, `.planboard/ui-refactor` 1.4); counts, EXIF, dates, sizes in `DarkroomTheme.label/figure`;
  no new cards; radius 8 for boxes; accent only on the one primary action/selection.
- Tier D (editor, collage, video studio, merges, watermark) keeps `EditorTheme` — check only.
- Never commit project.pbxproj, Localizable.xcstrings, .merge_file_*, duo-review-*.json, DesignTrial/.
- Sims: iPhone 17 26.5 `77DA57D3…`, iPad 13 26.5 `93124CE9…`, Duo 27.1 `6E3CE306…`. sim-clean after each row.
- Canvas versions after last publish (ui-refactor 5.3, 6/12): iPhone `1796499692-4863`, iPad `1796499765-b791`, Duo `1796499803-938e`
  (unchanged on get_artifact = no user edits, repo is current). Board paths on canvas: `project/<file>`.

| # | Area | Code | Boards | Status |
|---|------|------|--------|--------|
| 1 | Shared list helper | DarkroomTheme `.themedList()`, `ListSectionHeader`; DESIGN §2a | — | done |
| 2 | Library | LibraryScreen, LibraryListView, EmptyLibraryView, grid section headers | Main, LibraryList, LibraryMore, LibrarySelect, EmptyLibrary, DC_Library (+ iPad sidebar) | done |
| 3 | Search | SearchSuggestionsScreen, AdvancedSearchSheet, DateRangePickerSheet | Search, AdvancedSearch, DateRange | done (boards publish with row 4) |
| 4 | Viewer + Metadata | PhotoDetailScreen info panel, Share sheet | Viewer, ViewerMore, Metadata, Share, ViewerCloudDownload | done (+ iPad inspector, InfoKeywords, ViewerRating) |
| 5 | Album screens | AlbumDetail, SmartAlbumDetail, SmartAlbumEditor, OnThisDay, Hidden, AddToCollection, CustomizeCollections | AlbumDetail, SmartAlbum, SmartAlbumEditor, OnThisDay, Hidden, AddToAlbum | done |
| 6 | Settings | SettingsScreen + AI, CameraDatabase, CompressionPresets, Widget settings, Sources settings | Settings, SettingsAI, SettingsAIProvider, CameraDatabase, CompressionPresets, WidgetSettings, SettingsSources | done |
| 7 | Statistics | StatisticsScreen, ChartEditorSheet | Statistics, ChartEditor | done (+ donut Total centre) |
| 8 | Duplicates · Compare · Bursts | DuplicatesScreen + sheets, PhotoCompareScreen, BurstFramesScreen | Duplicates*, Compare, BurstFrames, DeleteCopies, DeletePermanent | done (Burst/Compare/DuplicatesCompare tier D; Choose Copies sheet → row 16 sweep) |
| 9 | Backup | Backup* screens | Backup* | done (iPad shell has no Backup entry — pre-existing, unchecked on iPad) |
| 10 | Sources + Ingest | AddSourceSheet, IngestScreen, IngestOptionScreens | AddSource, Ingest, IngestProgress, SourceIndexing | done (Duo inner Collections has no Sources group — pre-existing, card screen unchecked on Duo inner/iPad) |
| 11 | Servers | ServerImport/*, ServerUpload/* | ServerList, ServerForm, ServerBrowser, ServerUpload, UploadedToServer | todo |
| 12 | On This iPhone | OnThisIPhoneScreen, KeepOnIPhoneSheet | OnThisIPhone/IPad, KeepOnIPhone/IPad | todo |
| 13 | Event Albums | EventAlbumsScreen | EventAlbums* | todo |
| 14 | Creations · Video tools | CreationsScreen, video projects, VideoCompression, VideoCompare, VideoTrim, CompressionScreen | Creations, VideoProjects*, VideoCompress*, VideoCompare, VideoTrim, Compress | todo |
| 15 | Support · Unlock · Onboarding | Support*, UnlockSheet, OnboardingScreen | Support, SupportThread, Unlock, Onboarding | todo |
| 16 | Export · External display | FileExport/*, ExternalDisplay | Export, ExternalDisplay, ExternalScreen, MenuBar | todo |
| 17 | Tier D check | editor, collage, video studio, panorama/focus/stack, watermark | — (check only) | todo |
| 18 | Cleanup | delete DesignTrial + its rootView hook; final sweep all tabs on 3 devices; carry-overs from ui-refactor 7.1/7.2: iPad title pill overlapping the date header when scrolled, iPad sidebar status line over the last row (On Server), Duo rail buttons measured 29x36 vs board 48, Cull numbers (tier?), viewer centre transport discs 0.28 vs IconDisc, 48pt controls (SelectionBarViews, ViewerInspector), list-row ticks vs selection ring, red "marked for delete" outlines, `.orange` warnings (DataColors.warning?), VideoCompression/Compression tier-D primary buttons, scrim role (~21 dimming layers), `.trailing -10` SmartAlbumRuleRow, EmptyLibrary glyph radius | — | todo |

**Paused 2026-12-05 after row 10** (user): code refactor first — shared UI components and rules in code so
the next theme/UI change touches few files. Resume at row 11 once that lands, on top of the new components.

Mac app: not in this loop (separate target and canvas) — ask the user after row 18.
