# Darkroom loop — every screen (DESIGN.md §2a)

User 2026-12-05: "loop apply all màn hình". Branch `design/darkroom`. One row per iteration:
code + the matching boards (PH/IP/DI/DC, always dark), build, screenshot on iPhone + iPad + Duo inner,
two review rounds, commit (explicit paths), publish boards. This header is the loop's memory — read it
first after a compaction; never clear the session.

Rules per row (since ui-refactor, 2026-12-06 — the code side is composed, not drawn; CLAUDE.md, DESIGN.md §2b):
- Colours from `@Environment(\.theme)` roles (page, surface, raised, hairline, textPrimary/Secondary/Tertiary, fill,
  fillStrong, overlayPill, accent/accentFill/onAccentFill, label()/figure()); tier D from `theme.tools` / `DataColors`.
- Lists/forms through `.themedList()`; rows `ThemeRow`; section headers `ListSectionHeader` / `SectionHeader` /
  `TitledSection`; caps `.themeCaps`; badges `StatusBadge`; pills over photos `PhotoOverlayPill`; selection `.selectionRing`;
  the one end-of-sheet action `.primaryAction` / `themeActionBar`; empty states `ThemeEmptyState`; rules `Hairline`.
- No new cards; radius 8 for boxes; accent only on the one primary action/selection; spacing on the 4/8/12/16/20/24 scale.
- `Tools/design-lint` must not grow (baseline only shrinks).
- Tier D (editor, collage, video studio, merges, watermark) keeps `EditorTheme` — check only.
- Never commit project.pbxproj, Localizable.xcstrings, .merge_file_*, duo-review-*.json, DesignTrial/.
- Sims: iPhone 17 26.5 `77DA57D3…`, iPad 13 26.5 `93124CE9…`, Duo 27.1 `6E3CE306…`. sim-clean after each row.
- Canvas versions after last publish (row 16, 6/12): iPhone `1796519492-142d`, iPad `1796519494-6cd1`, Duo `1796519496-ae39`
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
| 11 | Servers | ServerImport/*, ServerUpload/* | ServerList, ServerForm, ServerBrowser, ServerUpload, UploadedToServer | done 2026-12-06: every List/Form `.themedList()`, headers `ListSectionHeader` (+ `isBusy` spinner for discovery), folder glyphs grey, Add Connection white, Protocol value grey; 20 boards Darkroom. Left for row 18: ~60 `.secondary`/`.tint` sites, red/green/orange status literals (no status role yet), ServerBrowser literal paddings |
| 12 | On This iPhone | OnThisIPhoneScreen, KeepOnIPhoneSheet | OnThisIPhone/IPad, KeepOnIPhone/IPad | done 2026-12-06: status card + album chips `.panelBox()`, Keep sheet `.themedList()` + `ListSectionHeader` + mono sizes, theme text roles, Retry white, meter used segment `fillStrong`; 8 boards Darkroom. Open: kept-meter/progress accent (beyond the one-primary rule?), shortfall red (no status role), failed row + loading not on boards |
| 13 | Event Albums | EventAlbumsScreen | EventAlbums* | done 2026-12-06: every section header (incl. years, In Photos Now) `ListSectionHeader`, theme text roles, place/row icons grey, Add Place white; 19 boards Darkroom. Known content drift (boards ≠ code, not theme): returning-state rows (new events, Review N), writing copy and "N of M" subtitle, Duo inner keeps settings column on Writing/Done, row glyphs on phone Done. Add Place field is system `.roundedBorder` (no themed field component yet) |
| 14 | Creations · Video tools | CreationsScreen, video projects, VideoCompression, VideoCompare, VideoTrim, CompressionScreen | Creations, VideoProjects*, VideoCompress*, VideoCompare, VideoTrim, Compress | done 2026-12-06: Creations/Video Projects card `.panelBox()`, cover r-sm on `theme.fill` with grey glyph, subtitle tabular digits in textSecondary, Draft = `StatusBadge`; 12 boards Darkroom. VideoCompression/Compare/Trim/Compress are tier D (`theme.tools`), checked only, no change. Known drift: iPad Creations boards ahead of code (big cards, sort, month sections, context menu, delete alert); no-thumbnail cover state not on a board; empty-state action white on accent (row 18) |
| 15 | Support · Unlock · Onboarding | Support*, UnlockSheet, OnboardingScreen | Support, SupportThread, Unlock, Onboarding | done 2026-12-06: Support lists `.themedList()` + `ListSectionHeader`, compose rows and Read the Log white, status words white/grey (Shipped green), team author white, vote arrow accent only when voted; Unlock cards `.panelBox()` on every device, row icons grey, Restore white, week-bar track `theme.fill`; Onboarding hero white, row icons grey; 15 boards Darkroom. Status tint moved out of the Mac-shared SupportModel into an iOS-only extension. Not shot on sim: portal rows, threads, compose (no App Attest on simulator; email fallback shot instead). Open for row 18: Unlock primary button and `listHeader` hand-built (per-device height/fill), UnlockDot literal colours, Onboarding literal 28/32/40 paddings |
| 16 | Export · External display | FileExport/*, ExternalDisplay | Export, ExternalDisplay, ExternalScreen, MenuBar | done 2026-12-06: Export form and File Name `.themedList()` + `ListSectionHeader`, theme text roles, folder glyph grey (was system blue), menus tinted textPrimary; iPad card groups `.panelBox()` under mono caps headers; run/summary boxes `.panelBox()` with `ListSectionHeader`; External Display pill glyph white/grey (was accent), menu button tint textPrimary; 9 boards Darkroom (PH33–36, DI18, IP23, PH/DI/IP_ExternalDisplay). DC_/IP_Export are Video Studio, IP_ExternalScreen is the black screen, IP_MenuBar has no External Display part: unchanged. Not shot on sim: run/summary (needs a real export) and External Display (no second screen). Open for row 18: up-down menu chevron hand-drawn on 5 screens (a `MenuChevron` next to `DisclosureChevron`), summary green/orange glyph needs status roles |
| 17 | Tier D check | editor, collage, video studio, panorama/focus/stack, watermark | — (check only) | todo |
| 18 | Cleanup | delete DesignTrial + its rootView hook; final sweep all tabs on 3 devices; carry-overs from ui-refactor 7.1/7.2: iPad title pill overlapping the date header when scrolled, iPad sidebar status line over the last row (On Server), Duo rail buttons measured 29x36 vs board 48, Cull numbers (tier?), viewer centre transport discs 0.28 vs IconDisc, 48pt controls (SelectionBarViews, ViewerInspector), list-row ticks vs selection ring, red "marked for delete" outlines, `.orange` warnings (DataColors.warning?), VideoCompression/Compression tier-D primary buttons, scrim role (~21 dimming layers), `.trailing -10` SmartAlbumRuleRow, EmptyLibrary glyph radius; per-row check styles converge on `theme.accent` + `textTertiary` (ServerBrowserScreen 868/1008, AddSourceSheet 202, DuplicatesSummaryView 373, IngestScreen 268); green done checks (Compression, VideoCompression, FileServerForm, EventAlbums) need a status role; Mac EventAlbums boards still 0.5px | — | todo |

**Resumed 2026-12-06** at row 11 on top of the ui-refactor components (`.planboard/ui-refactor/PLAN.md` step 7 done).

Mac app: not in this loop (separate target and canvas) — ask the user after row 18.
