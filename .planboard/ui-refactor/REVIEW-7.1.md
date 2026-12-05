# Review 7.1 — component-consistency + design-reviewer (2026-12-06)

Hai agent đọc cả `ShotDex/` (trừ DesignTrial) sau bước 6. Lint: 159 vi phạm, 0 vượt baseline
(hand-shape 53, raw-color 36, system-font 20, system-color 13, accent-stroke 10, titled-section 8,
radius-style 8, hand-material 7, divider 3, hard-tint 1). Mục dưới là phần lint không thấy hoặc chưa sửa,
xếp theo đợt trong PLAN.md (7.1a…g). Đường dẫn tính từ `ShotDex/`. "=px" = pixel giữ nguyên dưới darkroom.

Không bàn ở đây (chờ user): lề tầng D 14/16, thang chữ tầng D (3.3f), khe vòng chọn swatch 1,5/3,5.

## 7.1a — còn đi vòng theme (=px)
- `Features/Library/LibraryListView.swift:989` ô ảnh `.tertiarySystemFill` → `theme.fill` qua `applyTheme`.
- `Features/Shared/PhotoGridCollectionView.swift:2686,2694` đọc tĩnh `Theme.darkroom.overlayPill`; badge video bo 8 tay
  (≠ `PhotoOverlayPillMetrics.tagRadius`). `:2715,2720` `.secondaryLabel` → `textSecondary`. `:2669` `.secondarySystemBackground`
  (chưa có vai trò).
- `Features/Editing/PhotoEditorScreen.swift:5153,5164` saveCard: `AppAccent.color` → `theme.accent`; nền grouped → `.panelBox()`.
- `Features/VideoStudio/VideoInspectorControls.swift:407` tint cứng (gốc Video Studio là `.tint(.white)`).
- `Features/Albums/SmartAlbumRuleRow.swift:484-486` `Color(uiColor: .secondaryLabel)` + bản `nsColor` — file dùng chung Mac,
  `Theme` chỉ có iOS: giữ, ghi lý do.

## 7.1b — fill / hairline chưa có vai trò
- `Color(.secondarySystemFill)` ~15 chỗ: `FileExport/FileNameTokenGrid:23`, `Ingest/IngestOptionScreens:92`,
  `Albums/SmartAlbumRuleRow:112,231,270,303`, `Albums/SmartAlbumConditionsBar:137`, `Library/CaptionKeywords/KeywordTokenField:28`,
  `Settings/PhotoWidgetSettingsScreen:278,816`, `Ingest/IngestScreen:235`, `Library/SearchSuggestionsScreen:497,660`,
  `Unlock/UnlockSheet:675` → vai trò mới `fillSecondary` (=px).
- `Color(.separator)` viền tay: `CaptionKeywords/CaptionKeywordSheet:296`, `Library/LibraryInspector:270`, `Unlock/UnlockSheet:583`,
  `Shared/OriginalDownloadModal:292` → `theme.hairline` (đổi px nhẹ).
- `Color(.systemFill)` chọn/bật: `App/Shell/ShellSplitView:1121`, `Duplicates/DuplicatesScreen:1638`, `Unlock/UnlockSheet:753`
  (`LiquidGlassTabBar:119` là chrome trước 26: giữ).
- Placeholder `systemGray*`/`tertiarySystemBackground`: `Albums/AlbumCoverTile:184`, `OnThisIPhone/OnThisIPhoneScreen:396`,
  `Sources/SourceRowView:76`, `Creations/CreationsScreen:398`, `Duplicates/DuplicatesScreen:1328`.

## 7.1c — đường kẻ, chữ hoa, tiêu đề nhóm
- `Divider()` ngoài Menu → `Hairline` (D: `.toolRule`): `Statistics/StatisticsScreen:412`, `Albums/AlbumsScreen:680`,
  `Albums/SmartAlbumDetailScreen:349`, `Duplicates/DuplicatesScreen:1139`, `Library/SelectionBarViews:755`,
  `VideoStudio/VideoInspectorControls:276`, `Collage/CollageFrameInspector:286`, `Editing/EditorMaskPanels:197,283`,
  `Editing/EditorMarkupPhonePanel:426,439,454`, `Editing/EditorToolPanels:131`,
  `Editing/PhotoEditorScreen:2463,3679,3825,3849,3875,3888,3926,3941` (kiểm từng chỗ có nằm trong Menu không).
- `.textCase(nil)` sau header: `Library/ViewerInspector:396`, `Library/LibraryInspector:216`, `Shared/SourceDeletionFlow+App:125`,
  `Editing/LookImportReportSheet:102`. `.textCase(.uppercase)` tay: `Utilities/UtilitiesScreen:473`, `Collage/CollagePanelViews:233,273`.
- titled-section còn lại: `ServerImport/OnServerScreen:45`, `Shared/PhotoFilterMenu:69` (có thể là Menu), `Support/SupportScreen:93`,
  `Support/SupportThreadScreen:30`.
- Chevron tay: `Ingest/IngestScreen:165` (`chevron.right`), `App/Shell/ShellSplitView:1133` (mũi tên mở rộng xoay 90°).

## 7.1d — trên ảnh: pill, scrim, kính
- Pill đen tay (0,45/0,6/0,55): `Shared/PhotoCompareScreen:616,771`, `Library/LivePhotoPlayerView:75`, `Library/VideoTrimScreen:122,208-210,275`,
  `CaptionKeywords/CaptionKeywordSheet:280`; tầng D: `Editing/EditorImageStage:1406`, `VideoStudio/VideoTimelineTracks:1320` (→ `editorGlass`).
- Scrim `black.opacity(0.28–0.7)` ~21 chỗ → vai trò `scrim` mới.
- Vật liệu tay: `Editing/PanoramaMergeScreen:312,331,348`, `Editing/CompressionScreen:816`, `Shared/AdjustLocationSheet:124`.

## 7.1e — nút chính, empty state
- `.borderedProminent` làm nút chính: `Shared/ToolInspectorLayout:111`, `Library/PhotoDetailScreen:1340`, `Backup/BackupListScreen:130,157,161`,
  `Albums/HiddenPhotosScreen:160`, `Creations/CreationsScreen:182`, `Albums/OnThisDayScreen:474`, `Backup/BackupFormSheet:80`,
  `ServerUpload/ConnectAsScreen:82`, `ServerImport/ServerBrowserScreen:409,438,627,655,1110`, `Editing/CompressionScreen:598,680,1037`,
  `Shared/OriginalDownloadModal:36,97,127,131`, `FileExport/FileExportSheet:219`, `Library/LibraryScreen:1145,1221,1805`,
  `Editing/PhotoEditorScreen:5122` — trừ action trong empty state.
- Empty state tay: `Library/SearchSuggestionsScreen:334`, `Library/FrameSearch:337` (→ `ContentUnavailableView.search`),
  `Settings/PhotoWidgetPickers:75`, `Library/LibraryScreen:1237`, `EventAlbums/EventAlbumsScreen:581`.

## 7.1f — tầng D, viền accent
- Màu số: `Editing/EditorTheme.swift:87-104` (9), `VideoStudio/VideoMediaGridView:260,262,439,531`, `VideoSessionFooter:27`,
  `VideoShortcutListCard:161`, `VideoTimelineView:570`, `VideoFrameTrimChrome:37`, `VideoTimelineTracks:1228` → `ToolsPalette`/`DataColors` (=px).
- accent-stroke: `Library/EmptyLibraryView:360`, `Library/VideoTrimScreen:215`, `CaptionKeywords/KeywordTokenField:67,87`,
  `Duplicates/DuplicatesSummaryView:217`, `Editing/EditorImageStage:124,1856`, `Editing/EditorMaskPanels:174,930`, `Editing/EditorTextPanel:345`,
  `Editing/PhotoStackScreen:277`; `PhotoWidgetSettingsScreen:278-282` chip chọn tự viền.
- `Editing/EditorMaskPanels:168,354,915,919` `accent.opacity(…)` ở tầng D: nếu là chọn UI thì `chipSelected` (FS-03.12).

## 7.1g — số đo
- Khoảng cách 6/10/14/18: `Library/FilterTokenBar:194`, `Library/ViewerInspector:271,274`, `Library/EmptyLibraryView:179,328,340`,
  `Library/SlideshowScreen:353,466`, `Albums/SmartAlbumEditorSheet:211`, `Albums/SmartAlbumRuleRow:258`,
  `Albums/SmartAlbumConditionsBar:103,212`, `Duplicates/DuplicatesScreen:1388,1693,1700`. Đề xuất luật lint `spacing-literal`.
- `.padding(.trailing, -10)` `Albums/SmartAlbumRuleRow:98`; radius `.app(size*0.25)` `Library/EmptyLibraryView:160`, `.app(2)`/`.app(7)`
  `Collage/CollageCanvasView:572,577`.
- Pill 36 `Duplicates/DuplicatesScreen:172`.

## Chuyển DARKROOM_LOOP / cần quyết định
- Cull (`Library/Cull/*`) toàn số tay — chưa biết tầng C hay D; làm ở hàng của màn đó.
- Nút giữa viewer `Library/PhotoDetailScreen:2635,2701-2757,2908` (đĩa 0,28 → `IconDisc` 0,55 là đổi thấy rõ) — cần board.
- Nút 48pt (`SelectionBarViews:167,637,663`, `ViewerInspector:179`), hàng 52/56 `VideoTrimScreen:104,163` — đối chiếu board.
- Dấu tick chọn ở hàng list (14 chỗ `checkmark.circle.fill`) vs vòng chọn — chọn một thành phần, cần board.
- Viền đỏ "đánh dấu xoá" `Shared/PhotoCompareScreen:538`, `Library/FilterTokenBar:204`, `Bursts/BurstFramesScreen:605,666` — có thể cố ý;
  so với Duplicates.
- `.orange` cảnh báo/iCloud nhiều nơi (§3.2 cho phép) — có thể thêm `DataColors.warning`.
