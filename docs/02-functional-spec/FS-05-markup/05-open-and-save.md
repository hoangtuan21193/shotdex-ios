# FS-05.05 — Mở và lưu Markup

`FS-05.05` · `Features/Markup/` · `ShotDexMac/Markup/` · cập nhật 2026-12-26

**Một câu:** mở Markup từ đâu, và lưu ra gì với từng loại ảnh.

## 1. Quy tắc

- **Save as Copy là lựa chọn chính**, Save Changes là lựa chọn hai.
- **Ảnh trong thư mục và trên server không bao giờ bị ghi đè**; ở đó không có Save Changes.
- Lưu hỏng thì **ở lại màn Markup**, các lớp còn nguyên, và nói vì sao.

## 2. Lối vào

| Từ đâu | Điều kiện |
|---|---|
| Trình xem ảnh: nút **Markup** | ảnh tĩnh và Live Photo; video không có nút |
| Menu của lựa chọn: **Markup** | bật khi chọn **đúng một** ảnh, không phải video |
| Utilities › Create: hàng **Markup** | mở ô chọn ảnh trước, chọn xong vào Markup |
| Menu bar iPad và Mac: **Image › Create › Markup** | như menu của lựa chọn |
| Ảnh server: menu của ảnh | tải bản gốc về rồi mở |

Mở lại một ảnh đã Save Changes thì các lớp cũ còn sửa được. Bản lưu bằng Save as Copy là ảnh phẳng, mở ra không
có lớp nào.

## 3. Màn hình

- Trên cùng: Undo, Redo. **Close** và **Save** ở hàng đáy trên iPhone và Duo ngoài, ở thanh trên trên iPad và
  Duo dọc; Duo ngang có Save đầu rail phải.
- Không có thanh công cụ của editor, histogram hay dải ảnh. Tiêu đề là **Markup**, iPad và Mac thêm tên file.
- **Save mờ khi chưa có gì đổi** so với lúc mở.
- Close khi đã đổi: hộp hỏi **Discard Changes** (đỏ) và **Keep Editing**. Chưa đổi thì đóng luôn.

## 4. Màn Save Markup

| Mục | Nội dung |
|---|---|
| Format | **JPEG** (mặc định) · HEIC; nhớ lựa chọn lần trước |
| Metadata | **All Metadata** · No Location · No Metadata |
| **Save as Copy** | *A new photo in Photos, dated and placed like this one. A Live Photo is saved as a still.* |
| **Save Changes** | *Changes this photo. Photos keeps the original, so you can revert it any time.* |

- Format và Metadata chỉ áp cho Save as Copy. Save Changes giữ nguyên ngày, vị trí và metadata của ảnh.
- iPhone và Duo ngoài là sheet từ đáy; iPad và Duo trong là thẻ giữa màn; Mac là sheet dưới thanh công cụ.
- Lưu đi qua cổng lượt miễn phí / mở khoá như mọi lệnh lưu khác, có câu riêng cho Markup.
- Đang lưu thì nút hiện vòng quay và khoá cả hai nút.

## 5. Ảnh trong Photos

| | Save as Copy | Save Changes |
|---|---|---|
| Kết quả | ảnh tĩnh mới, đủ độ phân giải | chính ảnh đó đổi |
| Ảnh gốc | không đụng | Photos giữ; **Revert** trả về |
| Live Photo | ra ảnh tĩnh | vẫn động, lớp hiện ở mọi khung |
| Lớp | đã nướng vào ảnh | còn sửa được khi mở lại |
| Sau khi lưu | đóng, mở tới ảnh mới | đóng, ảnh cập nhật tại chỗ |

HEIC không mã hoá được thì lưu JPEG và báo cho người dùng. Ảnh mới vào album ShotDex như mọi ảnh app tạo ra.

## 6. RAW

- RAW mở được như ảnh thường; bản lưu ra là JPEG hoặc HEIC, không bao giờ là RAW.
- Cặp RAW+JPEG hỏi mở bản nào trước khi vào, cùng câu hỏi với các công cụ khác.
- RAW iOS không đọc được thì báo tên file và lý do, không mở màn Markup.
- Save Changes trên RAW: Photos giữ file RAW gốc, ảnh hiển thị thành bản đã markup.

## 7. Ảnh trong thư mục

- Màn Save chỉ còn **Save as Copy**, giải thích *A new file next to the original. The original is not changed.*
- Tên `DSCF4127 (edited).jpg`, trùng thì thêm số. Ảnh HEIC có thể giữ HEIC.
- Ghi vào file tạm ẩn rồi mới đổi tên, nên không bao giờ thấy file dở.
- Thư mục chỉ đọc hoặc ổ đã rút thì báo rõ, lớp còn nguyên.

## 8. Ảnh trên server

- Nút lưu là **Export…**, mở sheet xuất như Collage: Original Folder · Photos Library · Other Folder · Share.
- Tên `‹tên›_edited.‹đuôi›`, trùng thì thêm `(2)`. File gốc trên server không đổi.
- Mất kết nối lúc gửi thì ở lại Markup và cho thử lại.

## 9. Tiêu chí nghiệm thu

| # | Cho | Khi | Thì | Chứng minh bằng |
|---|---|---|---|---|
| AC-70 | ảnh JPEG đang xem | chạm Markup | màn Markup mở, "Add a layer", Save mờ | `MarkupModelTests` + ảnh từng máy |
| AC-71 | video đang xem | mở menu | không có Markup | `CommandCatalogTests` |
| AC-72 | chọn 0, 1, 2 ảnh, rồi 1 video | mở menu của lựa chọn | Markup chỉ bật với đúng 1 ảnh | `CommandCatalogTests` |
| AC-73 | Utilities › Create | chạm Markup, chọn 1 ảnh | ô chọn ảnh rồi màn Markup | kịch bản ui-drive + ảnh |
| AC-74 | ảnh đã cắt 1:1 từ trước | thêm chữ, Save Changes | ảnh vẫn 1:1 và có chữ | `MarkupModelTests` |
| AC-75 | 1 lớp vừa thêm | Close | hỏi Discard Changes / Keep Editing; Keep Editing giữ lớp | `MarkupModelTests` + ảnh |
| AC-76 | chưa đổi gì | Close | đóng ngay, không hỏi | `MarkupModelTests` |
| AC-77 | ảnh Photos 24MP | Save as Copy, JPEG | thư viện thêm 1 ảnh cùng kích thước, ngày, vị trí; ảnh cũ y nguyên | `OutputGateTests` + máy thật |
| AC-78 | như AC-77, No Location | Save as Copy | ảnh mới không có GPS, còn ngày và máy | test đọc lại metadata |
| AC-79 | như AC-77, No Metadata | Save as Copy | ảnh mới không có EXIF máy, lens, GPS | test đọc lại metadata |
| AC-80 | ảnh Photos | Save Changes | cùng một ảnh, ngày và vị trí không đổi, Revert bật | `MarkupModelTests` + ảnh |
| AC-81 | ảnh vừa Save Changes | mở lại Markup | các lớp còn đó và sửa được, chữ là token | `MarkupModelTests` |
| AC-82 | ảnh vừa Save Changes | Revert | ảnh gốc trở lại, không còn lớp | `PhotoReverterTests` |
| AC-83 | Live Photo | Save as Copy | ảnh tĩnh mới có lớp | test + máy thật |
| AC-84 | Live Photo | Save Changes | vẫn là Live Photo, lớp có ở mọi khung | test + máy thật |
| AC-85 | ảnh RAW đọc được | thêm chữ, Save as Copy | ra JPEG đủ độ phân giải, RAW không đổi | test với RAW mẫu |
| AC-86 | cặp RAW+JPEG | chạm Markup | hỏi mở bản nào, mở đúng bản đã chọn | `MarkupModelTests` + ảnh |
| AC-87 | RAW iOS không đọc được | chạm Markup | báo tên file, không vào màn Markup | `MarkupModelTests` + ảnh |
| AC-88 | ảnh trong thư mục | Save as Copy hai lần | `‹tên› (edited)` và bản đánh số; gốc cùng mã băm; không có Save Changes | `OutputGateTests` |
| AC-89 | ảnh trên server | Export… → Original Folder | file `_edited` cạnh file gốc, gốc không đổi | `ServerEditMenuTests` + server thử |
| AC-90 | hết lượt miễn phí, chưa mở khoá | chạm Save as Copy | màn mở khoá với câu của Markup; đóng lại thì lớp còn nguyên | `PurchaseGateTests` |
| AC-91 | thư mục chỉ đọc | Save as Copy | báo lỗi, vẫn ở Markup, lớp còn nguyên | `OutputGateTests` |
| AC-92 | Mac, chọn 1 ảnh | Image › Create › Markup | màn Markup có 8 loại lớp; không có nút Pen, Marker, Sign, Presets | `MacCommandMapTests` + ảnh |

**Chưa chứng minh được:** AC-70…AC-92 — chưa có code; cột cuối là cách sẽ chứng minh.
