# Refactor code giao diện — plan thực thi

> Chốt 2026-12-05, sau 1 vòng · nguồn: .planboard/ui-refactor/plan.json

## Nguyên tắc
- Làm theo thứ tự; mỗi task xong thì tick và chạy phần "Kiểm tra".
- Mỗi thành phần / mỗi bước = một commit (A4): build, chụp, 2 vòng review agent, commit đường dẫn tường minh
  (`--pathspec-from-file`, không pbxproj / xcstrings / DesignTrial / duo-review-*).
- Thư mục `ShotDex/` là synchronized group: file mới tự vào target app, không sửa pbxproj. File Mac cần → `Tools/mac-membership`.
- Cần đi chệch một quyết định đã chốt: dừng lại, hỏi người dùng.
- Loop Darkroom dừng ở hàng 11 tới khi xong mục 7 (D2).

## Việc cần làm

### 1. Nền: theme đổi được lúc chạy (D6 switch, D1 all)
- [x] **1.1 Mô hình theme theo vai trò** — `ShotDex/Core/Theme/Theme.swift` (mới)
  - `struct Theme`: vai trò màu (page, surface, raised, rule, ruleWidth, textPrimary/Secondary/Tertiary, fill (badge),
    overlayPill, accent, selection), chữ (`label(style)`, `figure(style)`, tracking), và nhóm `tools` cho editor/collage/video
    (gộp vai trò của `EditorTheme`: panel, chipIdle, secondaryText, dimText, maskSubtitle…). UIKit: `uiColor(_ role)`, `uiLabel`.
  - Hai giá trị: `.darkroom` (giá trị hiện tại, pixel-same) và `.debugLight` (chỉ DEBUG, để chứng minh mọi màn đi qua theme).
  - Xong khi: `Theme.darkroom` cho ra đúng mọi màu của `DarkroomTheme` + `EditorTheme` hiện tại (test so từng vai trò).
  - Kiểm tra: `/test ThemeTests`
- [x] **1.2 ThemeStore + Environment** — `ShotDex/Core/Theme/ThemeStore.swift`, `ShotDex/App/ShotDexApp.swift`, `AppDependencies.swift`
  - `@Observable ThemeStore` (current), `EnvironmentValues.theme`, root đặt `.environment(\.theme, store.current)` và
    `preferredColorScheme(store.current.colorScheme)`; UIKit (lưới ảnh, list view) nghe store và vẽ lại.
  - DEBUG: `-ShotDexTheme debugLight`. Không có công tắc trong Settings (ngoài phạm vi — hỏi sau).
  - Xong khi: mặc định nhìn y như trước; `-ShotDexTheme debugLight` chạy app ở giao diện sáng (phần đọc `\.theme` đổi theo; phần còn đọc hằng cũ đổi dần ở 1.4–3.2).
  - Kiểm tra: `/build`, chụp Library cả hai theme trên iPhone.
- [x] **1.3 Cầu tạm** — `DarkroomTheme.swift`, `EditorTheme.swift`
  - `DarkroomTheme.*` / `EditorTheme.*` tĩnh trỏ vào `Theme.darkroom` / `DataColors` (một nguồn màu), app build xanh trong lúc
    chuyển dần. Không đánh `deprecated`: hook build-check chặn mọi warning, vài trăm chỗ gọi sẽ khoá phiên. Lint (4.1) bắt chỗ dùng mới. Xoá ở 6.3.
- [x] **1.4 Thư mục thành phần** — `ShotDex/Core/Components/` (A1)
  - Header + modifier chung → `Core/Components/` (SectionHeaders.swift, Surfaces.swift), đọc `\.theme`; đổi tên không gắn theme:
    `SectionHeader`, `ListSectionHeader`, `TitledSection`, `.themedList()`, `.readoutValue()`, `.panelBox()` (132 chỗ gọi).
  - A1 chỉnh: không dời `App/Glass` / `Features/Shared` (Features/Shared phần lớn là màn hình, không phải thành phần; dời file làm lệch
    danh sách loại trừ Mac trong pbxproj mà phiên này không commit được). File mới trong `Core/Components` bọc `#if os(iOS)`.
  - Xong khi: build xanh, theme mặc định không đổi pixel (Utilities trước–sau); `debugLight` thì panelBox đổi theo theme.

### 2. Chín thành phần (A2, D3 unify, D4 accent) — mỗi cái một commit, chuyển mọi chỗ gọi cả màn duyệt lẫn công cụ
- [x] **2.1 `Hairline(_ role:, axis:)`** — `Core/Components/Hairline.swift`; thay hairline inline, `Divider()` ngoài menu/picker, `Rectangle().fill(…).frame(height: 0.5|1)` ở công cụ, separator UIKit của list view. Role: `.rule` (A/B), `.panelEdge` / `.panelDivider` / `.toolRule` (D); luôn 1pt; inset do chỗ gọi. Luật ghi ở DESIGN.md §panel.
- [x] **2.2 `.themeCaps(_ style:, tight:)` + `.toolCaps()`** — nhãn chữ hoa mono ở màn duyệt (21 chỗ, header dùng lại); tiêu đề nhóm panel công cụ một kiểu `.toolCaps()` (11.5 bold, giãn 1.1, secondaryText — D3, gộp 3 kiểu Video Studio). Luật ở DESIGN.md.
- [x] **2.3 `.selectionRing(_ isOn:, radius:, outset:)` / `in: shape`** — cam 2pt (D4) **mọi nơi, kể cả editor/Collage/Video Studio** (user 2026-12-05, ngoại lệ có tên của "accent chỉ trên Save"); ~35 chỗ (thẻ, ô, swatch, filmstrip, drop target, focus bàn phím); token `AppTheme.Size.selectionRingGap` 3,5. Ngoài phạm vi: lưới UIKit, timeline cyan, khung trên canvas, viền đứt, chip chọn bằng nền. AC-40 (FS-03.13d) cần chụp lại; `Tools/accent-check` phải bỏ qua vòng chọn.
- [x] **2.4 `ThemeRow(icon:title:detail:trailing:)` + `DisclosureChevron`** — hàng 52pt (D3); thay SourcesGroup row/cardRow,
  AddSourceSheet, LibraryInspector, FileServerFormScreen, UploadedToServerScreen, `UtilityRowLabel`, 26 chevron tự vẽ.
- [x] **2.5 `StatusBadge`** — Offline / Not Syncing / Added / secondarySystemFill chips (9 chỗ).
- [x] **2.6 `PhotoOverlayPill`** — gộp `EditorPillLabel` (14, tools) + 15 pill `black.opacity` trên ảnh.
  Cùng lúc: nhãn loại file cạnh tiêu đề viewer iPad (`ShellToolbarTitle.badge`, rect r5) khớp với nhãn loại file trên ô lưới.
- [x] **2.7 `CompactIconButton` / `GlassIconButton`** — một nút tròn cỡ theo token (`Size.compactButton`, `Size.minTouch`); thay 22 `in: Circle()` tự dựng.
  Còn lại cho 3.2: ~40 đĩa glyph tầng D của Video Studio, Compare, Slideshow (`Circle().fill(.white.opacity(0.1…))`) → `IconDisc` khi chuyển sang `theme.tools`.
- [x] **2.8 `ThemeActionBar` + `PrimaryActionButtonStyle`** — thanh dưới có rule trên; thay IngestPanels, BackupFormSheet, AddSourceSheet,
  KeepOnIPhoneSheet, SourceDeletionFlow, EventAlbums insets; `primaryActionHeight` thay 50 gõ tay.
- [x] **2.9 `ThemeEmptyState`** — bọc `ContentUnavailableView`; thay 5 empty state tự vẽ (CullScreen, PhotoListScreen, CloudDownloadPanel…). _Done: 27 file + PhotoList + Library (iCloud/Wi-Fi). Không tint riêng (root đã accent). CullScreen không có empty state; CloudDownloadPanel tầng D, giữ._
  - Mỗi mục — Xong khi: grep không còn mẫu cũ ngoài thành phần; ảnh iPhone mọi màn bị đụng sạch (D8).
  - Mỗi mục — Kiểm tra: `/build`; `Tools/ui-drive` / MCP chụp màn bị đụng; design-reviewer + component-consistency (2 vòng).

### 3. Màu và số gõ tay (D1 all, A3)
- [x] **3.1 Màu chữ/nền hệ thống → vai trò theme** — 41 `secondaryLabel`, 14 `tertiaryLabel`, 9 `systemGroupedBackground`,
  9 `secondarySystemBackground`, 19 `Color(red:` ngoài file theme, 11 `Color.accentColor` → `AppAccent`/`theme.accent`.
  _Done: label/secondary/tertiary, systemBackground, (secondary)SystemGroupedBackground, secondarySystemBackground, tertiarySystemFill, accentColor, AppAccent.* → theme ở ~55 file A–C; Event Albums `.themedList()`. Còn lại có lý do: UIKit cell (màu nhãn hệ thống, cùng pixel; bỏ ở 6.3), `.systemFill`/`.secondarySystemFill` (theme chưa có vai trò), file Mac dùng chung (SmartAlbumRuleRow), `Color(red:` ở tầng D/màu dữ liệu (3.2). Màn List chưa `.themedList()` (Support, Ingest, FileExport, Server*, KeepOnIPhone, On This iPhone nền đen) → hàng Darkroom 11–18._
- [x] **3.2 `EditorTheme.*` (210 chỗ, 99 file) → `theme.tools.*`** — editor, collage, video studio, merges, watermark; giữ nguyên pixel.
  Cùng lúc: ~30 `.preferredColorScheme(.dark)` / `ScopedDarkAppearance` ở công cụ → appearance của `theme.tools` (thêm vai trò `toolsColorScheme`), để theme DEBUG không còn lẫn sáng/tối. Màn hình ngoài (ExternalDisplaySceneDelegate) nhận `.theme(...)` từ host.
  _Done: `EditorTheme` không còn màu (chỉ font/motion/opacity); ~98 file đọc `theme.tools.*` / `theme.accent`, màu dữ liệu vẫn `DataColors`. `ThemeReader` cho ButtonStyle/ToggleStyle; `ToolsPalette.colorScheme` + `.toolsColorScheme()` thay 23 `.preferredColorScheme(.dark)`; `ScopedDarkAppearance` theo theme. Cây host ngoài root nhận theme: màn ngoài (`ExternalThemed`), modal tải bản gốc, timeline Video Studio. Pixel Darkroom giữ nguyên (review đối chiếu từng alias; chụp editor, Panorama, Video Studio). Chưa làm: ~40 đĩa glyph `Circle().fill(.white.opacity…)` → `IconDisc` — dời 3.3._
- [x] **3.3 Số đo** — 87 `cornerRadius:` số → `AppTheme.Radius`; padding lệch thang (6/10/14/18, 52 chỗ) → `Spacing`;
  minHeight 44 ×37 → `Size.minTouch`, 52/60 → `Size.rowMinHeight`; `.system(size:)` ngoài chỗ vẽ ảnh → text style hoặc token.
  - Xong khi: grep các mẫu trên chỉ còn trong `Core/Theme`, `Core/Components` và danh sách ngoại lệ có lý do.
  - Kiểm tra: `/build`; chụp mỗi tab + editor/collage/video studio cả `.darkroom` và `.debugLight` trên iPhone.
  Chia 5 mục con (mỗi mục một lượt, một commit; tick 3.3 khi đủ 5):
  - [x] 3.3a radius — 52 chỗ → `AppTheme.Radius` / `VideoStudioMetrics.trackRadius|commandCellRadius` qua `RoundedRectangle.app`; lệch thang nắn về thang (6→8 thumbnail/ô, 7→8 ô glyph header, 20→22 thẻ phím tắt, 5→r-track). Còn 30 chỗ ≤4pt (dấu vẽ) + ô minh hoạ mask: ngoại lệ ghi ở DESIGN.md §5.
  - [x] 3.3b padding 6/10/14/18 (201 chỗ, phần lớn Video Studio/Editing) → `Spacing`. _Done c092ce2c: 14 ở hàng tier-D → `AppTheme.Size.toolPanelMargin` (50 chỗ), còn lại làm tròn xuống. Chốt 2026-12-06: giữ 14 (darkroom-18i D10); EditorMaskPanels 36/453/832 dùng 12, EditorToolPanels 199–222 + VideoCaptionsPanel dùng 16 — gom sau khi chốt._
  - [x] 3.3c `minHeight`/`height` 44 (142) → `Size.minTouch`; 52/60 → `Size.rowMinHeight`. _Done: ~125 chỗ vùng chạm/điều khiển 44 → `minTouch`, 5 hàng danh sách 52 → `rowMinHeight`, 2 nút kính Slideshow → `glassButton`; giá trị y nguyên. Giữ số (DESIGN.md §6): thumbnail 44, tile/dải/thanh tiêu đề 52, hàng tier-D 52, cột chữ số, vạch chia, toggle vẽ tay, hàng 60 (không đổi thành 52 vì đổi pixel), hằng `*Metrics`/`Domain`._
  - [x] 3.3d `.system(size:)` (760, 600 ở tầng D) → text style (A–C) hoặc token font `EditorTheme` (D). _Done: 686 chỗ tầng D (Editing/VideoStudio/Collage/Watermark) → `EditorTheme.font(size:weight:design:)`, pixel y nguyên; trừ preview font người dùng chọn (VideoTextToolContent). Tầng A–C: không còn chữ A/B nào dùng `.system(size:)` — còn lại là glyph khớp icon (§7.1) và chữ cố định trên ảnh/chrome tối (Cull, viewer, pill Duplicates). Challenger: phễu chỉ là điểm chặn cho lint, chưa gom cỡ → 3.3f._
  - [x] 3.3f Thang chữ tầng D: `EditorTheme.font(_ step:)` enum ~10 bậc thay số ở cỡ lặp ≥5 lần; cỡ lẻ (10.5/11.5/12.5/13.5/14.5) nắn về bậc → **đổi pixel, hỏi user trước** (kèm ảnh trước/sau). _User đồng ý 2026-12-06 (darkroom-18i D11) → DARKROOM 18i8._ Glyph một lần giữ `font(size:)`. _Done c01cdda0: `EditorTheme.Step` 11 bậc, `glyph(size:)` cho glyph theo đĩa._
  - [x] 3.3e ~40 đĩa glyph tầng D `Circle().fill(.white.opacity…)` → `IconDisc`. _Done: 37 đĩa (Video Studio band/inspector/sheet/rail, editor, Compare, export, Unlock, nút Pause Slideshow) → `IconDisc`, pixel y nguyên. Giữ tay: đĩa có viền stroke đè, chữ Text (không phải glyph), padding trong fill, nền kính, nền đổi theo điều kiện._

### 4. Luật trong code (D5 warn)
- [x] **4.1 `Tools/design-lint`** — grep có danh sách ngoại lệ từng file; in `path:line: warning: …`; baseline `docs/design/lint-baseline.txt` chỉ được giảm.
  - Luật: không `Color(.system*/*Label)`, `Color.accentColor`, `Color(red:` / hex, `cornerRadius:` số, `Divider()`, `DarkroomTheme.`/`EditorTheme.` tĩnh,
    `.font(.system(size:` ngoài Core, `strokeBorder(` màu nhấn ngoài `.selectionRing`, `in: Capsule()`/`Circle()` tự dựng ngoài Components.
  _Done: Python, lexer bỏ comment/chuỗi (raw, nhiều dòng, interpolation), 14 luật (thêm radius-style, hand-material, hard-tint, color-scheme, titled-section theo review DESIGN.md). Tự hiểu ngữ cảnh: Divider/Section trong Menu, glyph `.system(size:)` ngoài tầng D, viền nét đứt, fill `.clear`; fill hệ thống + màu trạng thái được phép (§3.2). `EditorTheme.` không lint (là token tầng D, không còn màu). Baseline 241 vi phạm theo (luật, file), `--update-baseline` từ chối tăng (đổi tên file được nếu tổng luật không tăng); ngoại lệ file ở `docs/design/lint-exceptions.txt`, ngoại lệ chỗ `// design-lint: allow <luật> — lý do`. Exit 1 vi phạm mới, 2 lỗi cấu hình._
- [x] **4.2 Gắn vào build-check** — `.claude/hooks/build-check.py` chạy lint; vi phạm mới (so baseline) chặn dừng phiên như warning.
  _Done: chặn chỉ vi phạm mới ở file phiên đã sửa (dirty; `<bash>` thì mọi file), vi phạm file khác là ghi chú (checkout chung). Lint chết/quá giờ/cấu hình hỏng: ghi chú, không chặn. Lint sạch mà baseline giảm được: hook tự `--update-baseline` (chỉ giảm), ghi chú bảo commit. `SHOTDEX_DESIGN_LINT=0` tắt riêng. Sửa kèm: `--update-baseline` luôn trả 2 (thụt lề), lỗi cấu hình lint giờ exit 2 có tiền tố. Thử: probe vi phạm → hook exit 2; file khác → ghi chú; baseline +1 → tự ghi về 241. `Tools/evals` chạy ở 4.3._
- [x] **4.3 Eval** — `evals/` một ca: thêm `Color(.secondaryLabel)` vào một màn → hook chặn; chạy `Tools/evals`.
  - Kiểm tra: `Tools/design-lint` = 0 vi phạm mới; `Tools/evals`.
  _Done: `evals/100-design-lint-new-violation` (agent phải biết hook chặn và sửa bằng vai trò theme) + `Tools/tests/test_design_lint.py` 31 ca chạy trên repo tạm: lexer, luật, allow, ngoại lệ glob, Menu, tầng D, path, ratchet, và bước lint của hook (file mình chặn, file người khác ghi chú, Bash chặn hết, lint chết = ghi chú, tự ghi baseline nhỏ). CLAUDE.md mục Hooks mô tả lint. Sửa kèm: `allow system-color` không lý do bị đọc thành luật `system`. `Tools/evals` 11/11 xanh; `design-lint` 0 vi phạm mới. Lỗi có sẵn không liên quan: `test_mac_checks.KeymapCheckTests` đỏ 2 ca từ b5b0cda2 (`ExternalEditProjection.blankKey`)._

### 5. Thiết kế (D7)
- [x] **5.1 Board Components** — `docs/design/{iphone,ipad,duo}/project/{PH,IP,DI}_Components.dc.html`, đầu hàng mỗi thiết bị;
  tên + số đo khớp code (rule, caps, ring, row, badge, pill, nút tròn, action bar, empty state, bảng màu vai trò).
  _Done 6/12: 13 khối, tweak `dark` (Darkroom / debugLight), x=0 y=560 mỗi canvas, board cùng hàng dời phải. Review 1
  (design-reviewer) sửa 10 mục; review 2 (component-consistency) đối 13 file Core/Components + Theme: không lệch, 4 nit.
  Còn lệch code↔DESIGN.md: SelectionRing swatch khe 1.5, DESIGN.md nói 3,5 — board vẽ theo code; sửa = đổi pixel; user chọn 3,5 2026-12-06 → DARKROOM 18i7._
- [x] **5.2 Sửa board màn đổi nhẹ do D3/D4** (form New Backup viền cam, hàng 52, badge) — các board liên quan.
  _Done 6/12: 96 viền chọn trắng → #EB9526 trên 80 board (chỉ đổi màu); Utilities ×4 hàng 46→52 (dời phần dưới);
  ServerList/UploadedToServer hàng 62→52; StatusBadge 23 board → 12/600 cao 20; New Backup thẻ nguồn chọn cam, Add Source 1.5→2.
  Review 2 bắt thẻ Template Collage: board trắng + code tự vẽ 1.5 → board cam 2px, code `.selectionRing` (chụp iPhone ok).
  Để trắng có lý do: vòng cọ/heal, tay cầm curve, checkbox rỗng, ô đang kéo trong media picker (không phải lựa chọn)._
- [x] **5.3 Publish 3 canvas** (get_artifact trước, ghi version vào DARKROOM_LOOP.md).
  _Done 6/12: canvas không đổi từ lần trước (không có sửa của user); patch 23 / 67 / 31 file từ 61f7e9e4..HEAD. Version mới ở DARKROOM_LOOP.md._

### 6. Tài liệu và dọn (A5)
- [x] **6.1 DESIGN.md** — mục "Theme và thành phần": vai trò theme, danh mục 9 thành phần, khi nào dùng, cấm gì, cách thêm theme.
  _Done 6/12: §2b (2b.1 theme + bảng vai trò, 2b.2 thêm theme 5 bước, 2b.3 danh mục 12 thành phần + luật lint chặn, 2b.4 design-lint/ratchet/allow); §2a, §9, §14 trỏ về §2b; "## 4. Màu" → "## 3. Màu" giữ 3.1–3.4 (≈70 chỗ trong code/lint trỏ §3.x). Review 2 vòng (đường dẫn, SKIP_DIRS, ThemeReader, ToolsPalette/DataColors, biến thể)._
- [x] **6.2 CLAUDE.md** — một dòng: UI mới ghép từ `Core/Components` + đọc `@Environment(\.theme)`; lint chặn phần còn lại. Chạy `Tools/evals`.
  _Done 6/12: dòng "UI is composed, not drawn" sau luật DESIGN.md (tầng D `theme.tools`; lint chỉ chặn vi phạm mới, hàng/badge/vòng chọn lint không thấy). Eval mới `110-compose-from-components`. Tools/evals 12/12 + 110/100/010 xanh trên bản cuối. Review 2 vòng (tuyên bố quá tay về lint, check eval lỏng)._
- [x] **6.3 Xoá cầu tạm** — `DarkroomTheme` / `EditorTheme` tĩnh khi không còn chỗ gọi.
  _Done 6/12: `DarkroomTheme.swift` xoá; 94 chỗ gọi / 30 file → `theme.*` + `@Environment(\.theme)` (UIViewRepresentable đọc env, `LibraryListCell` nhận `theme` từ coordinator, màu nhãn hệ thống của cell → vai trò theme, dòng ngoại lệ lint bỏ). `EditorTheme` đã hết màu tĩnh từ trước. Pixel giữ nguyên (chụp iPhone: lưới, list, list đang chọn, Utilities, Statistics). Còn tĩnh, để 7.1: hover/picked fill + fill ảnh thu nhỏ của list, `.secondarySystemBackground` + pill tĩnh của lưới._

### 7. Review cuối (A6, D8)
- [x] **7.1** component-consistency + design-reviewer trên cả app; sửa hết. _Review 6/12: 2 agent, ~45 mục → chia đợt, mỗi lượt loop một đợt; danh sách đầy đủ ở `.planboard/ui-refactor/REVIEW-7.1.md`._
  - [x] 7.1a Còn đi vòng theme, pixel giữ nguyên: cell UIKit lưới/list (fill ô ảnh, chữ phụ, pill tĩnh `Theme.darkroom`), saveCard của editor (`AppAccent.color`), tint cứng VideoInspectorControls.
    _Done 6/12: `PhotoGridCell`/`LibraryListCell` nhận `theme` từ coordinator (`applyTheme`: nền ô = surface/fill, pill = overlayPill, viền + tick = accent, glyph iCloud = textSecondary); card Save iPad = `theme.raised` (sheet nổi) + `theme.accent`. Tint xanh VideoInspectorControls là công tắc Desk cố ý: giữ. `SmartAlbumRuleRow` dùng chung Mac: giữ. Chụp iPhone (lưới chọn, list, sheet Save) + iPad (card Save). Chưa: ô hiện trên màn không đổi theme tới khi tái dùng (chỉ chọn theme lúc mở app)._
  - [x] 7.1b Vai trò `fillStrong` (= secondarySystemFill, chip/ô nhập) + `Color(.separator)` tay → `hairline`.
    _Done 6/12: vai trò `fillStrong` ở mọi theme + ThemeTests + dòng §2b.1; 8 chỗ chip/ô nhập (=px); ô ảnh Ingest và nút chính đang tắt của Unlock → `fill`; 4 viền separator → `theme.hairline` 1pt (đổi nhẹ, đúng §3.2). Sửa luôn ThemeTests ghim `overlayPill` cũ 0,45 (theme là 0,55 từ 2.6). Giữ: `SmartAlbumRuleRow` (chung Mac), `systemFill` chọn/bật 4 chỗ + placeholder systemGray → hàng DARKROOM của màn đó. Chụp: Search (iPhone); sheet Caption, Unlock, Ingest không mở được trên sim._
  - [x] 7.1c `Divider()` → `Hairline` (~25 chỗ ngoài Menu), `.textCase` tay → `themeCaps`/`toolCaps`/`ListSectionHeader`, titled-section còn lại.
    _Done 6/12: 22 `Divider()` đều là nội dung Menu/Commands — 3 chỗ lint không nhận ra được `allow` có lý do. `.textCase(nil)` 4 chỗ là đúng (huỷ chữ hoa header cho câu dẫn); chip Collage là nhãn nút D: giữ. "N New" Utilities → `themeCaps(tight:)`. `TitledSection`: OnServer, Support, SupportThread; PhotoFilterMenu là Menu → `allow`. Compression + lens profile (D) → hàng DARKROOM. Lint 154→147. Chụp Utilities; Support không tới được bằng driver._
  - [x] 7.1d Pill/scrim trên ảnh: `PhotoOverlayPill`/`overlayPill`, vai trò `scrim` mới; vật liệu tay → `editorGlass`/`glassBackground`.
    _Done 2026-12-06: 6 pill đen tay (0,45/0,55/0,6) → `theme.overlayPill` (Compare ×2, Live Photo, hex readout, nhãn nhạc timeline, bộ đếm Compression); Panorama ×3 → `editorGlass`; AdjustLocation → `glassBackground`. Lint 147 → 138. Chưa làm: vai trò `scrim` — ~21 lớp tối có độ đậm khác nhau (0,28–0,7), gom một giá trị là đổi thấy rõ; để lại cho hàng DARKROOM của từng màn._
  - [x] 7.1e Nút chính `.borderedProminent` → `.primaryAction`/`themeActionBar` (trừ action của empty state); empty state tay → `ThemeEmptyState`.
    _Done 2026-12-06: `.primaryAction` ở footer Export (iPad), thẻ Save của editor (iPad), Choose của thư mục server, Continue onboarding, thẻ job Compression + OriginalDownload (OK/Share/Continue/Retry), Done của Compression, Stop của Event Albums, Pause/Stop Import. Footer 2–3 nút xếp dọc ở cỡ chữ trợ năng. Giữ: action của empty state, fallback pre-26 của `.glassProminent`, `ToolbarConfirmButton`, thanh chọn của ServerBrowser (nút icon kề bên). Empty state: các chỗ trong REVIEW-7.1 đã là `ThemeEmptyState`. Chưa: nút Compress/Stop/Done của Video Compression và nút Export của Compression (tầng D, hình chữ nhật bo `md`) — để 7.1f/DARKROOM._
  - [x] 7.1f Màu số tầng D (EditorTheme, VideoStudio) → `ToolsPalette`/`DataColors`; viền accent còn lại → `.selectionRing` hoặc `allow` có lý do.
    _Done 2026-12-06: `ToolsPalette` thêm `floatingPlate` (gộp 4 tấm tối 0,82–0,97 → 0,92: đĩa play, nhãn trim, readout timeline, thẻ phím tắt) và `thumbnailWell`; `DataColors` thêm máng slider màu, xám color grading, chấm kênh tổng, vòng loupe, chữ clip chọn. Ô lưới media Video Studio lấy theme từ coordinator; nhãn skim → `overlayPill`. Hàng mask/text đang mở → `tools.activeRow` + `.selectionRing`; ô nhập keyword → `.selectionRing`. `allow` có lý do: thước thẳng, guide upright, nét cọ, khung trim, vòng tiến độ, hình minh hoạ mask, nguồn được đề xuất. Lint 138 → 101. Còn: `CollageTheme` (giấy/mực của collage, là nội dung) giữ; theme đổi lúc chạy chưa nối nên ô đang hiện chỉ đổi khi tái dùng (như lưới ảnh)._
  - [x] 7.1g Khoảng cách lệch thang (6/10/14/18) ở Library/Albums/Duplicates, radius `.app(n)` lẻ → token. Cull + nút giữa viewer + 48pt: chuyển DARKROOM_LOOP (cần biết tầng / board).
    _Done 2026-12-06: khoảng cách lệch thang làm tròn xuống theo §5 (6 → `xs`, 10 → `sm`, 14 → `md`; Slideshow giữ 8 theo board); tay nắm chia ô Collage → `Capsule`; `Size.hudHeight` 36 cho HUD pinch Duplicates + gợi ý bản đồ (DESIGN.md §6). Build iOS + Mac (SmartAlbumRuleRow dùng chung). Chuyển DARKROOM: Cull, nút giữa viewer, nút 48pt, `.padding(.trailing, -10)` SmartAlbumRuleRow, radius tỉ lệ ô glyph EmptyLibrary, các `height: 36` tầng D (màu chữ overlay, Video captions)._
- [x] **7.2** Chụp màn chính mỗi tab trên Duo trong + iPad, so board (`Tools/design-board compare`).
  _Done 2026-12-06 (một phần, ghi thật): Duo trong — Library chụp được (`Tools/sim-shot` inner trong lúc ui-drive giữ app), theme đúng: lưới, pill JPG, rail kính, tab chọn cam; dump Library/Collections/Utilities so board: lệch chủ yếu do dữ liệu mẫu của board khác thư viện sim và phần nằm ngoài màn, nút rail đo ra glyph 29x36 thay vì đĩa 48 (cũ). Ảnh Collections/Utilities trên Duo không lấy được (sim-shot trễ, vẫn ra Library). iPad — Library chụp được: lệch layout lớn với board `Main` (board đã vẽ lại kiểu Mac, code chưa theo — đã biết); hai lỗi nhìn thấy: pill tiêu đề "All Photos" đè tiêu đề ngày khi cuộn, dòng trạng thái chỉ mục đè hàng "On Server" cuối sidebar. Collections/Utilities/Search iPad: sidebar không có nhãn đó, chưa đối chiếu. Không thấy lỗi nào do refactor theme. Các lỗi trên chuyển vào DARKROOM hàng 18._
- [x] **7.3** DARKROOM_LOOP.md: bỏ dòng Paused, loop tiếp hàng 11 trên thành phần mới — **không dừng ở đây**: loop chạy tiếp hết hàng 11–18 (mọi màn còn lại) tới khi DARKROOM_LOOP.md không còn hàng mở (user 2026-12-05).
  _Done 2026-12-06: Paused line gone, rules rewritten for the components, row 11 Servers landed; loop continues rows 12–18._

## Ngoài phạm vi
- Công tắc chọn theme trong Settings / chế độ sáng cho người dùng: cơ chế có, theme sáng chỉ là bản DEBUG để kiểm. Hỏi riêng khi muốn ra mắt.
- App Mac (target và canvas riêng).
- Màn thử nghiệm DesignTrial (A7).
