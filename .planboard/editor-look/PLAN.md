# Sửa ảnh đẹp như Video Studio — plan thực thi

> Chốt ngày 2026-12-12, sau 1 vòng · nguồn: .planboard/editor-look/plan.json

## Nguyên tắc
- Làm theo thứ tự; board (iPhone/iPad/Duo canvas) sửa trước, code sau, cùng commit.
- Mỗi việc: build, chụp iPhone + iPad + Duo trong, review 2 vòng (code + giao diện), commit đường dẫn cụ thể, publish canvas.
- Cần đi chệch quyết định đã chốt: dừng, hỏi người dùng.

## Việc cần làm
- [ ] **1. D1 núm thanh trượt = vạch trắng mảnh** — `ShotDex/Features/Editing/EditorSliderRow.swift` (panelTrack)
  - Xong khi: mọi slider panel/sidebar editor (phone, iPad, Duo) vẽ cursor vạch 4×18 như Video Studio; board PH*/IP*/DI* vẽ vạch.
- [ ] **2. D2 đầu bảng kiểu Video** — `Core/Components` (header chung), `EditorAdjustmentPanel`, `EditorToolPanels`
  - Xong khi: bảng chỉnh phone có ô hình + "Adjust" + nút nhóm "Light ▾" + Auto + Reset, hairline; bảng vẫn cao 246.
- [ ] **3. D4 bảng Crop gọn** — `EditorTransformPanel.swift`, `EditorToolPanels.swift`, `EditorImageStage.swift`
  - Xong khi: tỉ lệ = hàng pill cuộn ngang; Rotate/Flip/Straighten/Auto/Reset = hàng icon+chữ; Upright segmented; ✕/✓ là disc; không còn disc nổi trên ảnh.
- [ ] **4. D5 sidebar Duo inner giống iPad** — `EditorSidebar.swift`
  - Xong khi: Duo inner không còn chồng thẻ xám; histogram card có EXIF, Look row, Light mở, section ngăn bằng hairline.
- [ ] **5. A1 tab Presets chỉ chữ; A2 iPad thanh dài hơn**
  - Xong khi: tab Presets/My Looks/LUTs không icon; cột tên sidebar iPad hẹp lại, track dài hơn.

## Ngoài phạm vi
- D3 (dải histogram + EXIF dưới ảnh iPhone): người dùng chọn giữ như bây giờ.
