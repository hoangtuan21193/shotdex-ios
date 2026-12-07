# FS-03.17c — Editor iPhone Duo màn ngoài 466×678

> **Tên công cụ (2026-11-24, FS-21 Q5 / AC-54, INTENTS_LOOP row 22b):** trên màn hình **Edit → Adjust, Transform → Crop** (iPhone, Duo dọc và màn ngoài). Chữ "Edit"/"Transform" còn lại trong tài liệu này là tên cũ, cũng là tên `case` trong code (`EditorTool.edit/.transform`). iPad/rail rộng vẫn "Edit" tới FS-21 task 33.

`FS-03.17c` · tier D · `Features/Editing/` · cập nhật 2026-11-24

**Một câu:** gập Duo lại, editor dùng 382pt safe area của màn ngoài 466×678: băng trên cùng rộng hết 382; dưới nó ảnh và panel
rộng 326 bên trái, sáu công cụ và Save trong một cột 56 **cạnh** dải 84pt của hệ thống, không trong dải. Luật chung:
[17](17-wide-design.md) §3. Thay [FS-03.13d](13d-presets-batch-devices.md) §3 và AC-44/45.

## 1. Vì sao cột nằm cạnh dải 84, không trong dải

Bản 30/9 của file này đặt công cụ **trong** dải x382–466 (đo khi status bar ẩn thì dải nhận chạm). Hai quyết định sau đó
thay nó: DESIGN.md §10.1b (2026-10-04) "Editor ảnh đặt cột công cụ **cạnh** dải chứ không trong dải", và comment của
người dùng 2026-11-21 trên canvas Duo — dải 84 là **thanh dọc** của iOS 27.1 (`UITraitCollection.verticalBarEdge`),
iOS không nhường nó cho nội dung, làm theo API của Apple, không tự vẽ cột nút trong đó. Nên editor ở trong 382pt
của safe area; dải x382–466 để trống cho hệ thống (bảng vẽ sọc "system"). Sửa 2026-11-24 (INTENTS_LOOP row 19b).

## 2. Khung (mọi bảng `DC*`)

| Vùng | Số |
|---|---|
| Băng | x0–382 × y0–44 (`duoCoverBandHeight`), đĩa 34 **vẽ ở y9–43**, không dải nền: Back 16 · Undo 55 · Redo 94 · History 133 · Reset All 172 · Revert 211 · Recall 250 · Compare 293 · histogram 46×28 ở 332 (hết ở 378, 4pt trước dải). **Giống nhau trong và ngoài công cụ** (như băng Duo trong dọc): 4 đĩa trạng thái vẫn ở, Compare vẫn ở |
| Tên công cụ trên băng | không có, kể cả trong công cụ (ô sáng trên cột và VoiceOver nói tên) |
| Vùng ảnh | x0 y44, 326×300 |
| Panel | x0 y344, 326×300 (`duoCoverListHeight`), bo 22; y644–678 là inset home |
| Cột công cụ | x326–382 (56, `EditorToolColumn.width`), nền tối editor, từ y44 tới y644 |
| Ô công cụ | 52×54, x328, từ y52 bước 54 (tới y376); ô đang dùng chữ trắng đậm trên ô xám trắng 14% bo 10 (như dải iPhone, `ToolCellLabel`); còn lại trắng 38% (`EditorTheme.glyphIdle`); cả cột là một nhóm VoiceOver "Tools" |
| Save | chân cột: đĩa accent **✓** vẽ 36 (x336 y588–624), **vùng chạm 44×44** (x332–376 y584–628, `minimumHitTarget(drawnSide:)`), cách inset home 16 — cùng mẫu Save tầng D với `PH01`/`DIP1`: accent chỉ trên Save, glyph ✓ đen, không icon export (DESIGN.md §6 "Chiều cao chạm tối thiểu: 44×44" và §9; quyết 2026-11-23, row 18c) |
| Trong công cụ (Transform, Mask, Heal, Markup, Curve, Mask mới, lớp mới) | 6 ô vẫn hiện, ô đang dùng sáng, ô khác trắng 28% (`EditorTheme.glyphDisabled`, DESIGN.md §9 disabled) và không chạm được, kể cả VoiceOver (D10; ô đang mở là tiêu đề, Curve đọc "Adjust, Curve"); ở chân cột ✕ đĩa kính 44 (y528–572) trên ✓ đĩa trắng 44 glyph đen (y584–628), cách 12; glyph cả hai 17 semibold — chỗ của Save; **Save ẩn** tới khi ra. Curve (từ Edit hay từ mask) là công cụ trong công cụ như trên iPhone (FS-03.13b §2): ô Edit sáng, ✕/✓ ở chân cột |
| Dải 84 | x382–466: thanh dọc của hệ thống, app không đặt gì |

**Dải chết 0–19pt — đã chốt (a)** (người dùng 2026-11-24, row 19b2): 19pt trên cùng của màn ngoài không nhận chạm (đo trên
simulator), nên đĩa vẽ ở y9 như bảng và **vùng chạm của mọi nút trên băng bắt đầu ở y19, cao 44 (y19–63)**, 19pt cuối thò
xuống mép trên của ảnh (băng nằm trên ảnh, `zIndex`). Không gì chạm được ở y0–19. Ngang: mỗi vùng lấy nửa khe 5pt hai bên
nên các vùng nối liền từ x13,5 tới x380,5, không hở, không chồng (Compare nhận thêm 4pt dư của băng; ranh Compare |
histogram ở x328 = mép ô cột). Rộng 39 (đĩa), 41,5 (Compare), 52,5 (histogram) — **dưới 44 theo chiều ngang**, vì đĩa cách
nhau 39. Histogram nằm trên cột nên vùng chạm dừng ở y52 (ô đầu của cột) — **33 cao**, nút duy nhất dưới 44. Số:
`EditorLayoutMetrics.duoCoverBandHitPadding`, khoá bằng `EditorPanelLayoutTests.duoCoverBandTouchAreasClearTheDeadBand`.
**Cái giá (đã biết):** 19pt trên của ảnh (y44–63, chỉ ảnh dọc/vuông chạm tới — ảnh ngang 3:2 bắt đầu ~y85) thuộc về nút
băng: tay cầm trên của khung crop còn nửa tầm với, cọ mask/heal không bắt đầu được ở đó, pinch có một ngón ở đó mất ngón đó.
VoiceOver khung các nút là hình chữ nhật y19–63, lệch 10pt dưới đĩa vẽ. Đổi lại ảnh giữ đủ 300pt (phương án (b) hạ băng
làm ảnh mất 19pt).

⚠️ CẦN QUYẾT: **lỗ camera** — không còn liên quan tới editor (cột không vào dải), chỉ giữ cho Video Studio
(FS-12.07b).

## 3. Theo màn

- **Nhiều ảnh** (DC7): filmstrip 56 ngay trên panel, panel giữ 300. ⚠️ code màn ngoài chưa có filmstrip (`duoCoverBody` không gọi `filmstrip`) — row 19b ghi lại, chưa làm.
- **Curve** (DC8): nhóm trong Edit; đồ thị + cột 4 kênh 158×34 bên phải; Save vẫn hiện, ô Edit sáng.
- **Presets, My Looks** (DC2/DC9): lưới **3 cột**. **Mask mới, lớp mới** (DC10/DC11): lưới **4 cột** chia bề rộng 326.
- **Transform** (DC3): thước vừa khung ảnh 326 (lề 16 mỗi bên).
- **Mask** (DC4): hàng cọ trong panel (không thanh nổi — ảnh chỉ cao 300).
- **Save** (DC12): sheet từ đáy rộng cả 466, bắt đầu y150, bo trên.

## 4. Tiêu chí nghiệm thu

Thiết bị: iPhone Duo iOS 27, gập. Chụp `Tools/sim-shot <udid> out.png cover`. Script:
`ShotDexUITests/scripts/fs0317-duo-cover.json` (⚠️ chưa có; thay `duo-cover-editor.json`).

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-43 | Duo gập | mở ảnh, đi qua các màn như AC-18…AC-28 | `design-parity` PASS `DC1`…`DC12` (12 bảng) | ⚠️ chưa có |
| AC-44 | Duo gập, Edit | dump | Save và 6 ô nằm trong x326–382 × y44–644; không phần tử nào của app ở x ≥ 382 | ⚠️ chưa có — thay AC-44 của 13d |
| AC-45 | Duo gập, trong Transform | dump; chạm ô Mask | ✕ ở y528–572, ✓ ở y584–628 (x332–376), không có Save, 6 ô vẫn hiện; chạm Mask không đổi công cụ | ⚠️ chưa có — thay AC-45 của 13d |
| AC-46 | Duo gập, trong Transform | chạm ✓ | ra Edit; Save hiện lại ở y584–628; crop đã áp | ⚠️ chưa có |
| AC-47 | Duo gập, Edit, chưa sửa gì | chạm Back ở điểm (33, 46) — trong vùng chạm y19–63, dưới phần vẽ y9–43; rồi chạm (33, 14) | (33, 46): editor đóng; (33, 14): không gì xảy ra | ⚠️ hình học khoá bằng `duoCoverBandTouchAreasClearTheDeadBand` (row 19b2); **dump màn ngoài chờ người gập máy** — cần đo cả Undo (chạm + giữ), Compare, histogram ở y55 vì vùng thò ra ngoài khung 44 của băng |
| AC-48 | Duo gập, màn thư viện (status bar hiện) | dump | không phần tử nào của app ở x ≥ 382 (editor cũng vậy, §1) | ⚠️ chưa có |
| AC-49 | Duo mở, trong editor dọc | gập máy | editor ở màn ngoài theo bảng `DC*` tương ứng, chỉnh sửa còn nguyên | ⚠️ chưa có — cần người gập bằng tay |

**Chưa chứng minh được:** AC-43…AC-49 — code khung §2 có (row 19b, 2026-11-24: băng 382, cột 56 cạnh dải, Save ở chân, ✕/✓ 44, ô mờ trong công cụ; `EditorPanelLayoutTests.duoCoverColumnFitsBetweenBandAndHomeInset`), nhưng chưa chụp: simulator Duo đang mở và simctl không gập được — cần người gập bằng tay. Dải chết §2 đã chốt và code (row 19b2); AC-47 chờ dump màn ngoài.
