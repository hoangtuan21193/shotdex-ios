# Intent: ShotDex tập trung quản lý ảnh — bỏ sửa ảnh và làm video, giữ Create với Markup riêng

| Trường | Giá trị |
|---|---|
| Tác giả | Hoang Tuan (quyết định), Claude soạn |
| Ngày | 2026-12-26 |
| Trạng thái | accepted (người dùng duyệt plan và chọn từng quyết định D1–D6) |
| Tiến độ | **đang làm** — spec và board Markup có trước, code theo sau; `MarkupModel` và lưu ảnh đã có, màn Markup trên iPhone, iPad, Duo đã có (2026-12-27); lối vào trên iOS đã có (2026-12-27); màn Markup trên Mac đã có (2026-12-27), lưu thật vào Photos trên Mac chưa chạy; đã soát cả đợt Markup, sửa các lỗi ghi đè và mất lớp (AC-93…AC-98, 2026-12-27); iPhone, iPad, Duo không còn lối vào trình sửa ảnh (AC-99, 2026-12-27) hay vào Video Studio, Quick Video, Video Projects ([FS-06.01b §8](../02-functional-spec/FS-06-collections/01b-album-management-and-creations.md#8-tiêu-chí-nghiệm-thu), 2026-12-27), Duo màn trong chưa chụp; hai extension Edit in ShotDex, Add to ShotDex và lệnh Import Lightroom Edits đã gỡ trên mọi thiết bị (EX-05, FS-19 AC-53, 2026-12-27); Mac không còn lối vào trình sửa ảnh, Video Studio, Video Projects ([FS-18](../02-functional-spec/FS-18-mac-app/01-window-and-navigation.md) §5a, AC-299…AC-301, 2026-12-27), AC-302 (Rotate cặp RAW + JPEG trong Photos) chưa chạy; màn mua, Onboarding và tài liệu không còn hứa sửa ảnh hay làm video ([FS-27](../02-functional-spec/FS-27-one-time-purchase/README.md), 2026-12-27; chữ App Store Connect ở §9 chờ người dùng dán tay), board của các màn đã bỏ đã rời repo và canvas; mã trình sửa ảnh, Video Studio, Video Projects trên Mac đã xoá (2026-12-27); mã Video Studio, Quick Video và nhạc đi kèm đã xoá, dự án video đã lưu bị xoá khi mở bản mới (`v71`, 2026-12-27); mã trình sửa ảnh trên iOS đã xoá, bản sửa cũ vẫn vẽ như trước ([FS-28.05](../02-functional-spec/FS-28-resize-export-raw/05-earlier-edits.md), 2026-12-27); tài liệu, chuỗi chữ và script UI của các màn đã xoá đã dọn (2026-12-27); còn lại: `CLAUDE.md` và `.claude/` chờ người dùng duyệt; AC còn thiếu ghi ở cuối mỗi phần FS-05 |
| Nguồn | plan "ShotDex tập trung quản lý ảnh", các câu trả lời D1–D6 của người dùng |
| Spec sinh ra từ đây | [FS-05](../02-functional-spec/FS-05-markup/README.md), [OV-01 §3](../00-overview/OV-01-product-goals-and-scope.md#3-phạm-vi-hôm-nay) |

## Problem — vấn đề

ShotDex đang là ba app trong một: quản lý ảnh, sửa ảnh kiểu Lightroom, dựng video kiểu CapCut. Hai phần sau
tốn nhiều màn hình và công bảo trì nhất, trong khi điều app làm khác người khác là đọc metadata, lọc, thống kê
và quản lý thư viện lớn. Người chụp đã có app riêng để chỉnh màu và dựng phim.

Có một việc nhỏ trong editor vẫn cần khi quản lý ảnh: đặt chữ, mũi tên, chữ ký lên ảnh. Hôm nay muốn làm phải
mở cả editor.

## Proposed outcome — kết quả mong muốn

- App chỉ còn quản lý ảnh cộng nhóm **Create**: Collage, Combine Photos, Widgets, Markup.
- **Markup** mở thẳng từ một tấm ảnh, không qua editor, và lưu ra ảnh mới.
- Không còn lối vào, màn hình, dữ liệu hay code của trình sửa ảnh, Video Studio và Quick Video.
- Mọi việc quản lý ảnh hôm nay vẫn chạy như cũ.

## Đã chốt (người dùng)

| # | Câu hỏi | Chốt |
|---|---|---|
| D1 | Markup lưu thế nào | ảnh mới là chính, sửa chính ảnh là lựa chọn hai; ảnh trong thư mục luôn ra file mới |
| D2 | Tên công cụ | **Markup** |
| D3 | Ảnh trên server | có Markup, không có Create Video |
| D4 | Video tạo từ ảnh | "bỏ luôn quick video": bỏ mọi lệnh tạo video, trên mọi máy |
| D5 | Dự án Video Studio đã lưu | xoá luôn |
| D6 | Khi nào xoá code cũ | làm liền một mạch, không giữ lại sau cờ |

**Giữ lại:** Collage · Focus Stack · HDR · Panorama · Stack Exposures · Widgets · xoay ảnh · Trim · Revert ·
Resize · Compress Videos · watermark lúc xuất. Trim và Compress Videos ở lại vì không tạo video mới từ ảnh.

**Bỏ:** Adjust, Crop, Mask, Heal, Film, Presets màu, History của editor; Video Studio; Quick Video.

## Affected users and systems — phạm vi ảnh hưởng

- **Màn hình:** trình xem ảnh, thanh chọn nhiều ảnh, Utilities, Creations, Settings, menu iPad và Mac.
- **Thiết bị:** iPhone, iPad, Duo trong và ngoài, Mac. Board mới: `*_Markup*` trên cả bốn canvas.
- **Dữ liệu đã lưu:** dự án video bị xoá khi nâng cấp database. Ảnh đã sửa vẫn mở được bằng Markup, bản sửa cũ
  giữ nguyên và Revert vẫn trả về ảnh gốc.
- **Extension:** extension sửa ảnh trong Photos đi cùng editor; widget và share extension ở lại.

## Constraints — ràng buộc

- Mac giữ đúng các loại lớp hôm nay: chữ, hình, ảnh, kính lúp. Không có vẽ tay, chữ ký, preset.
- Mac không nhận thêm Focus Stack, HDR, Stack Exposures, Widgets hay Trim trong đợt này.
- App chưa phát hành: không cần đọc lại công thức cũ, nhưng decode vẫn khoan dung.
- Ảnh gốc trong thư mục và trên server không bao giờ bị ghi đè.
- Không thêm dependency; giữ cả nhánh iOS 26 và trước đó.

## Open questions — câu hỏi còn mở

Không còn.
