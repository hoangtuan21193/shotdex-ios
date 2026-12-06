# Darkroom 18i — plan thực thi

> Chốt 2026-12-06 sau 1 vòng (mọi câu theo đề xuất) · nguồn: .planboard/darkroom-18i/plan.json

## Nguyên tắc
- Mỗi mục là một hàng trong DARKROOM_LOOP.md, một hàng mỗi vòng loop: code, build, chụp iPhone (+iPad/Duo khi màn có), hai vòng review, commit đường dẫn cụ thể, sửa board + publish.
- Đi chệch quyết định đã chốt: hỏi người dùng.

## Việc cần làm
- [x] **18i1 Status colour roles** — D1: `theme.success/warning/danger` (muted, every Theme) replace `.green/.orange/.red` in ~46 Features files (done checks, shortfall, summary glyphs, warnings, Backup "Can't Reach"); DESIGN §2b/§3 row. Board: boards with status text (Backup, Sources, Server list) on PH/IP/DI.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [x] **18i2 Progress not accent** — D2: progress bars + kept-meter white (`theme.textPrimary`-ish fill), accent stays on primary/selection. Board: Duplicates/Cull boards.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [x] **18i3 Scrim role** — D3: `theme.scrim` (50%) for popup/menu/sheet dimming layers; text-over-photo gradients keep. Board: boards that draw a dimmed backdrop.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [x] **18i4 Marked-for-delete** — D5: red outline → dim overlay (`theme.scrim`) + small red trash badge (`theme.danger`) in Duplicates, Cull, Bursts; D4 list ticks unchanged. Board: Duplicates/Cull/Bursts boards.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [x] **18i5 Control sizes + transport** — D6: 48pt → `AppTheme.Size.minTouch` (SelectionBarViews, ViewerInspector:179, BurstFrames); D7: viewer transport discs → `IconDisc`. Board: viewer + selection bar boards.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [x] **18i6 Tier-D primaries + Save sheet** — D8: one accent primary per tool screen (Compression, VideoCompression, PhotoStack 339/560, Panorama 263/298); D9: editor Save sheet + LookImportReportSheet on `.toolsColorScheme()`. Board: tool screen + editor Save boards.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [ ] **18i7 Ring gap + tier-D margin** — D12: swatch SelectionRing gap 1.5 → `selectionRingGap` 3.5 (widen swatch row if rings touch); D10 keep 14: fold EditorMaskPanels 12 and EditorToolPanels 199–222/VideoCaptionsPanel 16 into `toolPanelMargin`. Board: swatch + panel boards.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [ ] **18i8 Tier-D type ramp** — D11 (ui-refactor PLAN 3.3f): `EditorTheme.font(_ step:)` ~10 steps, odd sizes 10.5/11.5/12.5/13.5/14.5 snapped; before/after shots. Board: editor/collage/video boards font sizes.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.
- [ ] **18i9 Cull figures + Unlock** — A1: Cull numbers → `theme.figure()`; A2: UnlockSheet → `.primaryAction` + `ListSectionHeader`. Board: Cull/Unlock boards.
  - Kiểm tra: build + `Tools/design-lint` (không tăng) + ảnh màn bị đụng.

## Ngoài phạm vi
- D4: giữ tick tròn cho hàng danh sách (không đổi).
- D10: lề tầng D giữ 14 (chỉ gom các chỗ lệch về token, 18i7).
