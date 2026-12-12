# FS-03.18 — Cảm giác sửa ảnh như Lightroom

`FS-03.18` · `ShotDexKit/Render/PhotoRenderService.swift` · `Features/Editing/PhotoEditorController.swift` ·
`EditorToolPanels.swift` · `EditorHistogramCard.swift` · `EditorHistorySheet.swift` · `EditorImageStage.swift` ·
cập nhật 2026-11-23 (§6 vị trí Compare: user 2026-11-22)

Intent [2026-11-14-editor-feel-like-lightroom](../../_intents/2026-11-14-editor-feel-like-lightroom.md) · bằng chứng
[Lightroom Develop RE](../../_research/2026-11-14-lightroom-develop-re.md) · quyết định
`.planboard/editor-lightroom/DECISIONS.md`.

## 1. Nháp khi kéo, nét khi thả (D1)
- Trong một cử chỉ liên tục (thanh trượt, núm, bánh xe, đường cong, kéo mask), preview vẽ ở **chất lượng tương tác**:
  cạnh dài = ½ cạnh hiển thị (tối thiểu 640 px), **bỏ** khử nhiễu, làm nét, lens blur, hạt film. Mọi thứ khác
  (màu, tông, đường cong, mask, film look, LUT, crop, hình học) vẫn vẽ.
- Thả tay: một lần vẽ **chất lượng cuối** như hiện nay (debounce 90 ms giữ nguyên). Ảnh lưu ra không đổi.
- Lần vẽ cũ đang chạy bị huỷ giữa các tầng (A3); chỉ khung mới nhất được hiện.
- Ảnh gốc đã giải mã cho lần vẽ nét được giữ lại (A2, làm 2026-11-23): `PhotoRenderService.keptBaseImage` giữ **một**
  ảnh — ảnh gốc đã giải mã và thu về đúng cỡ lần vẽ nét (cạnh dài = `settleDimension`), half-float trong không gian
  làm việc của CIContext (2400 px ≈ 33 MB). Đổi ảnh hoặc đổi cỡ (zoom) thì bỏ ảnh cũ **trước**, rồi mới giải mã ảnh
  mới — không bao giờ giữ hai. Cỡ lần vẽ nét trên 2400 đi theo bậc 400 px (tới 4800), để pinch chỉ rơi vào vài cỡ;
  cỡ quá trần thì giải mã như cũ và giữ nguyên ảnh đang giữ. Không giữ khi quá trần: 160 MB trong app, 48 MB trong extension (trần ~120 MB). Nhả khi
  đóng trình sửa (`close()` → `releaseDecodedOriginal(of:)`, chỉ của đúng ảnh đó) và khi hệ thống báo thiếu bộ nhớ
  (DispatchSource memory pressure, warning/critical). Trình sửa nhả mọi file nó đã xin giữ (đổi Source giữa chừng). Chỉ lần vẽ nét của trình sửa xin giữ (`keepsDecodedOriginal`);
  thumbnail, preloader, lưu ảnh vẫn giải mã như cũ. RAW chưa giữ (ảnh nền RAW đổi theo slider giải mã; chưa có file
  RAW để chứng minh cùng pixel). Cùng pixel: đường giải mã có thêm một buffer ngay sau bước thu nhỏ
  (`insertingIntermediate`), đúng chỗ ảnh giữ được đọc lại — thiếu buffer đó Core Image gộp bước thu nhỏ vào tầng sau
  và hai đường lệch tới 13/255 khi có làm nét.

## 2. Histogram (A1)
- Khi kéo: tối đa 5 lần/giây; khi thả: một lần sau khung nét. Mỗi lúc chỉ một lần tính; đang tính thì bỏ qua.

## 3. Xem thử look (D2)
- Đổi 14/11 (user chọn "Menu kèm ảnh xem thử"): nhấn giữ một ô Film, My Looks hay LUT vẫn mở menu như cũ (Rename,
  Share…, Export As, Delete), nhưng menu có thêm **ảnh xem thử** — ảnh đang sửa với look đó, cạnh dài 720, tên look ở
  dưới — và dòng đầu **Apply**. Lý do: nhấn giữ đã là menu của ô; giữ-để-xem sẽ lấy mất đổi tên/xoá.
- Đóng menu (chạm ra ngoài): recipe không đổi, History không thêm bước. Apply: áp look, một bước History. Chạm nhanh
  vào ô: áp ngay như cũ.
- Board: không vẽ menu đang mở (quy tắc canvas: không thêm board biến thể/menu mở).

## 4. Vùng cháy trên ảnh (D3)
- Card histogram có hai tam giác ở hai góc trên: trái = tắt đen, phải = cháy sáng. Chạm bật/tắt lớp phủ trên ảnh:
  **đỏ** nơi có kênh ≥ 254, **xanh** nơi mọi kênh ≤ 1 (cùng ngưỡng với histogram). Tam giác tô màu khi bật.
- Tính trên khung đã vẽ, ngoài luồng chính; tắt thì không tính.

## 5. Snapshot (D4)
- Sheet History có mục **Snapshots** trên danh sách bước: `+ Snapshot` hỏi tên (mặc định ngày giờ), lưu recipe
  hiện tại theo ảnh. Chạm một snapshot = quay về recipe đó (một bước History "Snapshot: tên"). Vuốt xoá.
- Lưu ở bảng `editor_snapshot` (dữ liệu người dùng), còn sau khi đóng trình sửa và mở lại.

## 6. So sánh chia đôi (D5)
- Nút Compare ◧ bật/tắt chế độ chia đôi; vạch giữa kéo được, trái = gốc, phải = đang sửa. Giữ ngón trên ảnh vẫn xem
  bản gốc như cũ. Phím `B` trên bàn phím iPad/Mac. Nút là nút thường như Undo: chạm = bật/tắt, không đọc giữ lâu.
- **Vị trí** (user 2026-11-22: băng theo board FS-03.17, Compare ở cuối băng, không `⋯`; thay bản 14/11 "Compare sau
  Redo, vào ⋯ trên iPhone có island"): Compare luôn là lệnh cuối ngay trước Save — trừ iPhone, nơi băng không còn Compare (2026-12-12, dưới).
  - **iPhone** (có hay không island): Back · Undo · Redo | histogram · Save, cách 5. **Không có nút Compare** (user 2026-12-12 "bỏ button compare này, nhường chỗ cho button histogram"; thay bản 22/11 histogram · Compare · Save): trên iPhone xem bản gốc bằng cách giữ ngón trên ảnh, không có chế độ chia đôi. Trên iPhone 17 có island: pill bắt đầu x 267 (mép phải island + 3), rộng 76×34, Save 348 (`EditorLayoutMetrics.editorPhoneBandHistogramWidth`). Không còn `⋯` (cũng là quyết
    định 30/9) và **không còn menu giữ lâu nút Undo** (user 2026-11-23 "bỏ mấy option đó luôn", hàng 18d; thay bản
    23/11 sáng đưa các mục cũ của `⋯` vào menu đó): Undo là nút thường, chạm = Undo, mờ khi không có gì để undo.
    History, Reset All, Revert to Original, Recall Last ShotDex Edit, Copy/Paste Edits không còn trên iPhone (Paste
    Edits vẫn ở lệnh chọn ảnh của Library; Fit/Fill còn chạm hai lần lên ảnh). VoiceOver: Undo chỉ có nhãn "Undo",
    không gợi ý, không thao tác riêng.
  - **Duo màn trong dọc** (băng ≥ 600pt, bảng DIP): Back · Undo · Redo … History · Reset All · Revert · Recall ·
    histogram 46×28 · Compare · Save.
  - **Duo màn ngoài** (bảng DC): Back · Undo · Redo · History · Reset All · Revert · Recall · Compare · histogram; Save ở
    dải 84. Không `⋯`. Menu giữ Undo giờ chỉ còn ở Duo (màn ngoài và màn trong dọc), mang Copy/Paste Edits, Fit/Fill, Source, mục Curve, tới khi làm lại băng Duo (FS-03.17b/c). Trong công cụ bốn đĩa History…Recall nhường chỗ cho tên công cụ (dải phải lúc đó chỉ có ✕ ✓; ô sáng theo 17c là hàng 19).
  - **iPad** (FS-21.02 §4, row 23a 2026-11-25): toolbar `[Show Sidebar | Back]` · tên file ▾ · công cụ ·
    `[Undo · Redo | History · Reset All · Revert · Recall | Fit · Hide Inspector | Compare]` · Save. **Không `⋯`**
    (người dùng 2026-11-23). Phím `B` = Compare, **luôn luôn** — kể cả khi có màn ngoài (người dùng 2026-11-27); làm đen
    màn ngoài trong Editor là `⇧B` (FS-26 §5).
  - **Duo màn trong ngang** (băng rộng): Back | … | Undo · Redo · Fit · `⋯` · Compare · Save (có gương khi panel
    ở trái). `⋯` của băng rộng còn tới khi FS-03.17b thay băng.
- Revert và Recall trên đĩa mờ khi không có gì để làm, không biến mất (FS-03.17 §3).

## 7. Lịch sử (D6)
Theo phiên như nay.

## 8. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-1 | recipe có khử nhiễu + làm nét + lens blur | render chất lượng tương tác | không chạy ba tầng đó; cạnh dài = ½ hiển thị (≥ 640) | ✅ `EditorRenderQualityTests` (e1f627ac) |
| AC-2 | như AC-1 | render chất lượng cuối | ảnh giống hệt render hiện nay (cùng pixel) | ✅ `EditorRenderQualityTests.finalUnchanged` — 6 nháp rồi thả = render thẳng, 0 kênh lệch (2026-11-23) |
| AC-3 | kéo liên tục | mỗi nhịp | preview dùng chất lượng tương tác; thả tay một render cuối | ✅ `PhotoEditorControllerRenderTests.dragDrawsDraftsThenOneSettle` — 10 nhịp: 5–8 nháp, đúng 1 render cuối (2026-11-23) |
| AC-4 | 10 nhịp trong 1 s | histogram | tính ≤ 5 lần + 1 lần sau thả | ✅ cùng test: lúc thả 2–4 lần, tổng 3–5, luôn có 1 lần sau khung cuối (2026-11-23) |
| AC-5 | thả tay 2 lần cùng ảnh | render cuối | ảnh gốc giải mã một lần | ✅ `KeptOriginalTests` (10 lần thả = 1 lần giải mã; đổi cỡ/ảnh/đóng = giải mã lại; cùng pixel 3000×2000 và 4000×2997) + `PhotoEditorControllerRenderTests.twoReleasesDecodeOnce`; 48 MP trên sim: giữ 33 MB, render cuối 0,19 s thay 1,10 s, đỉnh +33–59 MB thay +182 MB (2026-11-23). RAW chưa giữ |
| AC-6 | nhấn giữ ô film look | menu mở | ảnh xem thử look đó trên ảnh đang sửa; recipe không đổi, Undo vẫn tắt | ✅ iPhone `build/sa-shots/look-menu/l2-menu.png` |
| AC-7 | như AC-6 | chạm Apply | look áp, một bước History (Undo bật) | ✅ iPhone `l3-applied.png` + dump |
| AC-8 | bật tam giác phải, ảnh có vùng 255 | — | lớp đỏ đúng vùng đó | ✅ `ClippingOverlayTests` + iPhone screenshot (4829c507) |
| AC-9 | tạo snapshot "Ấm", sửa tiếp, đóng, mở lại | chạm "Ấm" | recipe về như lúc tạo | ✅ `EditorSnapshotStoreTests` + iPhone 26.5 `build/intents-loop/row16/snapshot-reopen/` (s1 tạo "Warm" sau Rotate, s2 xoay thêm, Discard, s3 mở lại = gốc, s4 History còn "Warm", s5 chạm → về đúng một lần xoay) (2026-11-23) |
| AC-10 | nút ◧ | chạm | chia đôi hiện, kéo vạch được | ✅ iPhone 26.5 nút ở cuối băng (hàng 18, 23/11): `build/intents-loop/row18/iphone/i2-split.png`, băng = PH01 (6/6 trong 2pt, `iphone-r2/r2-editor.json`); iPad 26.5: `build/intents-loop/row16/ipad-c2-split.png` + `ipad-c3-dragged.png`, băng mới `row18/ipad-e1-editor.png`; Duo trong ngang 27.1: băng = DI1 (7/7, `row18/duo/d1-editor.json`). Duo ngoài và Duo dọc chưa chụp (cần người gập/xoay) |
| AC-11 | mọi công cụ cũ | dùng | như trước | ⚠️ test hiện có xanh |
| AC-12 | iPad Pro thật, NR+sharpen bật | kéo Exposure | thời gian mỗi khung giảm so với trước (đo) | ⚠️ đo trên iPad |
