# Intent: Sửa ảnh mượt như Lightroom

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (người dùng) · Claude soạn |
| Ngày | 2026-11-14 |
| Trạng thái | accepted (planboard `.planboard/editor-lightroom`, 1 vòng, đồng ý mọi đề xuất) |
| Tiến độ | **đang làm** (2026-11-23) — FS-03.18 đã build (`e1f627ac`, `4829c507`, `57f8e849`, `ce5acb7b`, `5dcb2172`, `85b72df0`; bằng chứng `49a37ff0`); 23/11 (loop hàng 16+17, chưa commit): AC-5 làm xong — giữ ảnh gốc đã giải mã cho lần vẽ nét (một ảnh, half-float, trần 160 MB app / 48 MB extension, nhả khi đóng và khi thiếu bộ nhớ; RAW chưa giữ), 48 MP: render cuối 0,15–0,19 s thay 1,1 s; AC-2, 3, 4, 5, 9 ✅; AC-10 iPhone + iPad ✅ (Duo xem INTENTS_LOOP hàng 16); còn AC-11, 12 ⚠️ (đo trên iPad thật); vị trí Compare theo board FS-03.17: hàng 18 làm 23/11 (chưa commit) — Compare cuối băng trước Save mọi máy, iPhone bỏ ⋯ (menu giữ Undo), Duo ngoài/dọc có History · Reset All · Revert · Recall; FS-03.18 §6 viết lại |
| Nguồn | "Understand how edit image works in the Lightroom app, show me the evidence, and build for shotdex. Không được bỏ chức năng nào của shotdex, chỉ update giao diện và logic bên trong để shotdex hoạt động mượt hơn giống lightroom." |
| Bằng chứng | [docs/_research/2026-11-14-lightroom-develop-re.md](../_research/2026-11-14-lightroom-develop-re.md) (Lightroom Classic 15.6) |
| Spec | [FS-03.18](../02-functional-spec/FS-03-photo-editor/18-editing-feel-like-lightroom.md) |

## Problem
- Kéo thanh trượt khi đã bật khử nhiễu, làm nét, lens blur: ảnh trễ tay — mỗi nhịp vẽ đủ chất lượng ở tới 2400 px và
  tính histogram trên cùng hàng đợi.
- Mỗi lần thả tay giải mã lại file gốc; render cũ không dừng giữa chừng.
- Muốn so vài look phải áp rồi Undo; không có Snapshot; không có so sánh chia đôi dù code đã có; không thấy vùng
  cháy trên ảnh.

## Proposed outcome
Như Lightroom: kéo thì ảnh nháp theo tay, thả thì nét; histogram không làm chậm; giữ ô look để xem thử; Snapshot;
nút chia đôi; lớp cháy sáng/tắt đen bật từ histogram.

## Constraints
- Không bỏ chức năng nào: mọi công cụ, mask, heal, markup, preset, LUT, film, batch, Save/Save Copy, HDR, lens blur.
- Ảnh sau khi thả tay và ảnh lưu ra giống hệt hiện nay (cùng pipeline, cùng chất lượng).
- Snapshot là dữ liệu người dùng: bảng riêng, không vào `photo_metadata`.
- iPhone, iPad, Duo (Mac chưa có trình sửa ảnh).
