# Một kiểu giao diện cho Sửa ảnh, Video và Ghép ảnh — plan thực thi

> Chốt ngày 2026-12-08, sau 2 vòng · nguồn: .planboard/tierd-unify/plan.json

## Nguyên tắc
- Làm theo thứ tự; mỗi task xong thì tick và chạy phần "Kiểm tra".
- Áp cho iPhone, iPad, Duo (trong + ngoài) trong cùng việc (A1). Board sáng + tối sửa và publish cùng lượt (A3).
- Cần đi chệch một quyết định đã chốt: dừng lại, hỏi người dùng.

## Việc cần làm

### 1. Thanh trên và thanh công cụ
- [ ] **1.1 Một component thanh công cụ chung, tool đang mở = trắng trên ô xám, tool khác mờ** — `ShotDex/Core/Components`, `EditorToolBar`, `VideoStudioToolbar.swift`, thanh dưới Collage
  - Theo: D1 (tile)
  - Xong khi: Sửa ảnh, Video (dock iPhone, hàng dưới Duo, toolbar iPad), Ghép ảnh cùng một kiểu; `.isSelected` trait ở mọi nơi; board PH01/P1_Main/PH_Collage + iPad/Duo khớp
  - Kiểm tra: `/build`, ảnh chụp 3 màn trên iPhone, Duo inner, iPad
- [ ] **1.2 Nút cam góc phải là nút tròn hình ở cả ba; Ghép ảnh bỏ chữ Export; ✕/✓ của công cụ video dùng cùng nút tròn** — `Features/Collage`, VideoStudio tool header
  - Theo: D2 (disc), A2
  - Xong khi: không còn pill chữ ở thanh trên ba màn; board Collage iPhone/iPad/Duo sửa
  - Kiểm tra: `/build`, ảnh chụp

### 2. Bảng chỉnh
- [ ] **2.1 Thanh trượt trắng mọi nơi + đánh dấu mục đã chỉnh (chấm trắng, tên/số trắng đậm)** — `EditorValueSlider`, `VideoInspectorControls`
  - Theo: D4 (white-mark)
  - Xong khi: không còn thanh trượt cam trong Video; giá trị khác mặc định có chấm + chữ đậm; board PH01_Edit, P2/DI2 sửa
  - Kiểm tra: `/build`, ảnh chụp editor + panel clip video
- [ ] **2.2 Bảng Look của Video: hàng tab ngang + đầu mục chữ hoa thay thẻ 2×3** — `Features/VideoStudio/VideoLookPanel.swift`
  - Theo: D3 (row)
  - Xong khi: bảng Look không còn lưới thẻ; board F5_P_Looks, F5_DI_Looks, F5_IL… sửa
  - Kiểm tra: `/build`, ảnh chụp iPhone, Duo, iPad

### 3. Chỗ trống
- [ ] **3.1 Video iPhone: dự án dọc hoặc vuông thì khung xem lớn hơn, lấy phần trống dưới các làn** — `Features/VideoStudio/VideoStudioMetrics.swift`
  - Theo: D5 (preview)
  - Xong khi: dự án 9:16/1:1/4:5 trên iPhone, chưa mở công cụ, khung xem cao lên tới khi làn nhạc chạm gần dock; 16:9 không đổi; board P1_Main (tweak tỉ lệ dọc) sửa
  - Kiểm tra: `/build`, ảnh chụp dự án 16:9 và 9:16

## Ngoài phạm vi
- D6: bảng chỉnh Sửa ảnh giữ chiều cao cố định (người dùng chọn Giữ).
- D5 phương án làn cao hơn: không làm.
