# ShotDex tập trung quản lý ảnh — plan thực thi

> Chốt 2026-12-26 sau 1 vòng · nguồn: plan.json, DECISIONS.md · chi tiết file:line từng việc: MAP.txt (số việc cũ ghi trong ngoặc)

## Nguyên tắc
- Quyết định trong DECISIONS.md thắng MAP.txt: **không còn Quick Video ở đâu cả**, tên công cụ là **Markup**, dữ liệu dự án video bị xoá.
- Mỗi việc một commit, tự build được. Xoá kiểu nào thì xoá/sửa test của nó trong cùng commit.
- Không sửa migration đã đăng ký; chỉ thêm migration mới.
- Không commit: `ShotDexTests/DatabaseTests.swift` và `docs/design/lint-baseline.txt` (thay đổi có sẵn của người khác), `.merge_file_qorCQg`.
- Giữ: Collage, Focus Stack, HDR, Panorama, Stack Exposures, Widgets, Markup, xoay, Trim, Revert, Resize, Compress Videos, watermark khi xuất, toàn bộ quản lý ảnh.

## Đợt A — nền
- [x] A1 (1) Intent, FS-05 viết lại cho Markup độc lập có tiêu chí nghiệm thu, OV-01, board 5 màn (iPhone, iPad, Duo trong/ngoài, Mac)
- [x] A2 (2) Revert to Original trong màn xem iOS, cả video đã Trim
- [x] A3 (3) Revert cho ảnh Photos trên Mac
- [x] A4 (4) Xoay ảnh có chữ; không ghi đè chỉnh sửa không đọc được
- [x] A5 (5) iOS hiện và xuất đúng chiều xoay của ảnh thư mục
- [x] A6 (6) Chuyển điều khiển dùng chung ra Core/Components

## Đợt B — Markup
- [x] B1 (7) MarkupModel · [x] B2 (8) màn Markup iOS · [x] B3 (9) lối vào iOS + ảnh server
- [x] B4 (10) tách kiểu dùng chung Mac · [x] B5 (11) màn xuất Mac có watermark · [x] B6 (12) Markup Mac

## Đợt C — gỡ lối vào
- [x] C1 (13) photo editor iOS · [x] C2 (14, sửa) Video Studio + Quick Video + Create Video + Video Projects iOS, không thay bằng hàng nào
- [x] C3 (15) extension Edit/Add Look, Import Lightroom Edits · [x] C4 (16) Mac · [x] C5 (17) lời gói mua, tài liệu, board

## Đợt D — xoá code (gắn tag trước)
- [x] D1 (18) Mac Editor + VideoStudio · [x] D2 (20–22, sửa) toàn bộ VideoStudio, QuickVideo, Domain/Data video chỉ phục vụ tạo video; giữ picker, Trim, Compress; migration mới xoá dòng `video` trong creations
- [x] D3 (23) photo editor iOS · [x] D4 (24) Domain/Data của editor · [x] D5 (25) gọn recipe và renderer · [x] D6 (26) model Core ML, lensfun · [ ] D7 (27) tài liệu, agent, eval, chuỗi

## Ngoài phạm vi
- Quick Video cho Mac; Focus Stack/HDR/Stack Exposures/Widgets/Trim cho Mac (hôm nay chưa có).
